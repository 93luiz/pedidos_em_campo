# Research — Pedidos em Campo (001-pedidos-offline)

Decisões técnicas da Fase 0. Cada item: **Decisão**, **Motivo**, **Alternativas**. As fontes
são `docs/api-swagger.json` (contrato), a spec e a constituição.

## 1. O que o contrato diz (respostas às dúvidas de `REQUISITOS.md`)

| Dúvida | Resposta no Swagger |
|---|---|
| Campos do pedido | `uuid, status (draft/sent/invoiced), customer{uuid,name,document}, seller{uuid,name}, notes, total ("50.85"), version, created_at, updated_at`; o detalhe traz `items[]` com `product_uuid, product_name, quantity, unit_price, total, position`. |
| Paginação | `page`/`per_page` (máx. 100) com `meta{current_page, per_page, total, last_page}`. Vale para pedidos, clientes e produtos. |
| O que dispara o 409 | `PUT`/`PATCH status`: **E34** (status não permite) ou **E35** (versão desatualizada). O corpo é `ApiError` (`status`, `message`), **sem a versão do servidor**. |
| "Manter a minha" | Não há header nem flag: basta reenviar com `version` = versão atual do servidor (lock otimista no corpo). |
| uuid gerado no cliente | **Não.** `StoreOrderRequest` não aceita uuid; a API gera. |
| Token | Bearer de **6 horas, sem renovação**; `expires_at` vem no login. |
| Limites | Login: 10/min por chave+e-mail (429 com `Retry-After`). Criação de pedido: 60/min (429). |

## 2. Identidade do pedido criado offline

- **Decisão**: o pedido tem `id` local (uuid v4 do pacote `uuid`) como chave primária e
  `server_uuid` nulo até a criação ser aceita. A fila referencia sempre o `id` local.
- **Motivo**: a API gera o uuid; o id local nunca muda, então telas, rotas e fila não precisam
  ser remapeadas.
- **Alternativas**: trocar a PK pelo uuid do servidor após a criação (exige atualizar FKs e
  rotas abertas, frágil).

## 3. Fila de sincronização

- **Decisão**: tabela `sync_queue` com id autoincremento (ordem global), uma entrada por intenção
  (`create`, `update`, `status`) com `payload` JSON. A `version` **não** vai no payload: o
  processador usa `orders.server_version` no momento do envio, que é atualizada a cada resposta
  aceita (assim `create → status` funciona em cadeia).
- **Coalescência**: ao salvar, se a última entrada do pedido é do mesmo tipo (`create` ou
  `update`) e ainda não foi tentada (`attempts = 0`) ou está bloqueada por recusa, o payload é
  substituído em vez de criar outra entrada. Isso cumpre o edge case "edições incorporadas à
  criação" sem corrida com o envio em andamento (o processador incrementa `attempts` antes de
  enviar, na mesma transação de leitura).
- **Motivo**: menos requisições, nenhuma duplicata visível, regra simples de testar.
- **Alternativas**: montar o corpo no envio a partir do estado atual (perde o registro do que foi
  pedido e complica 422); nunca coalescer (viola o edge case da spec).

## 4. Processamento, retry e backoff

- **Decisão**: `SyncProcessor` single-flight (um `Future` em andamento por vez), disparado por:
  abertura do app, retorno ao primeiro plano, conexão detectada, login, escrita local e
  "tentar agora". Processa só entradas do usuário logado (FR-022), pegando a cabeça de cada pedido
  em ordem de `id`. Backoff exponencial `min(2^attempts × 2 s, 5 min)` + jitter, gravado em
  `next_attempt_at`; um `Timer` reagenda a próxima rodada. 429 usa `Retry-After`. Falha de rede
  tem teto de 30 s (ver §11).
- **Tratamento por resposta**:

  | Resposta | Ação |
  |---|---|
  | 2xx | Grava resposta do servidor (uuid, versão, status, itens, total) e apaga a entrada, na mesma transação. `synced` se não restam entradas. |
  | Sem rede, timeout, 5xx, 429 | `attempts++`, `last_error`, `next_attempt_at`; nada é descartado. Sem rede encerra a rodada. |
  | 401 | Limpa só o token, encerra a rodada; a entrada fica intacta (sem contar tentativa). |
  | 409 (E34/E35) | `GET /orders/{uuid}` → grava `server_snapshot`, `sync_status = conflict`; pendências do pedido ficam retidas. |
  | 422 / 403 | Grava `sync_error` (mensagem + erros por campo); retém só aquele pedido. |
  | 404 | Pedido excluído no servidor: `sync_error` explica e a única ação é "Descartar". |

- **Motivo**: cobre FR-018 a FR-023 com uma máquina pequena e testável; nada é descartado sem
  escolha do vendedor (princípio II).
- **Alternativas**: workmanager/background fetch (fora de escopo pela clarificação).

## 5. Conflitos (409)

- **Decisão**: como o 409 não traz a versão do servidor, o processador busca o pedido e guarda o
  JSON em `orders.server_snapshot`. "Usar a do servidor" substitui pedido e itens pelo snapshot e
  apaga as pendências. "Manter a minha" atualiza `server_version` com a do snapshot e reescreve
  as pendências do pedido em um `update` com o estado final local (mais `status` se o local já
  estiver `sent`). Se o snapshot não está em `draft`, só "usar a do servidor" é oferecido
  (FR-026).
- **Alternativas**: diff campo a campo/merge automático (complexo, fora do esforço alvo).

## 6. Leitura da lista (UI só lê SQLite) com scroll infinito

- **Decisão**: a lista observa um `Stream` do drift com `LIMIT` crescente. Ao chegar ao fim: se o
  banco já tem mais linhas, só aumenta o limite; senão, com conexão e `page < last_page`, busca a
  próxima página do servidor, grava e aumenta o limite. Pull-to-refresh rebusca a página 1.
- **Merge**: upsert por `(user_uuid, server_uuid)`; linhas `pending`/`conflict` nunca são
  sobrescritas (FR-011). Se a versão do servidor mudou, `items_loaded` volta a falso.
- **Exclusões no servidor**: em cada página recebida, pedidos `synced` locais dentro da janela de
  `created_at` da página e ausentes dela são removidos (varredura por janela, sem baixar tudo).
- **Alternativas**: ler a lista direto da API (proibido pela constituição); baixar todas as
  páginas sempre (custo alto em rede ruim).

## 7. Clientes e produtos

- **Decisão**: baixados por completo (`per_page=100`, todas as páginas) após login, ao abrir o
  app com conexão e no pull-to-refresh do seletor; substituição completa em transação. Produtos
  inativos ficam guardados (para exibir pedidos antigos) mas não são selecionáveis.
- **Alternativas**: busca sob demanda na API (não funciona offline).

## 8. Sessão, API key e segurança

- **API key**: vem de `--dart-define-from-file=env.json` (`API_KEY`, `API_BASE_URL`). No primeiro
  boot é copiada para o `flutter_secure_storage` e o interceptor lê de lá. Não há tela para ver ou
  editar a chave; sem chave o app mostra "App não configurado". **Trade-off (README)**: a chave
  fica embutida no binário e pode ser extraída por engenharia reversa; aceitável no desafio porque
  identifica o candidato, não o vendedor, e expira em 5 dias. Em produção, um backend/BFF
  intermediaria a chave.
- **Token**: `access_token`, `expires_at` e dados do usuário no secure storage. No boot, token
  com `expires_at` futuro → entra direto (mesmo offline); vencido → limpa o token e vai ao login.
- **401**: interceptor detecta 401 em rotas autenticadas (ignora `/auth/login`, cujo 401 é
  credencial inválida E27) e chama `SessionNotifier.expire()`, que apaga **só** o token. O
  `go_router` redireciona ao login com o motivo.
- **Logs**: sem `LogInterceptor` do dio; erros registrados sem headers nem corpo da requisição.
- **Alternativas**: tela de configuração da chave (rejeitada: a chave nunca aparece ao usuário).

## 9. Riverpod sem code generation

- **Decisão**: `flutter_riverpod` 3.x com `Provider`, `NotifierProvider`, `AsyncNotifierProvider`
  e `StreamProvider` declarados à mão. Dependências (db, dio, APIs, repositórios) são `Provider`s
  sobrescritos nos testes com `ProviderContainer(overrides: ...)`. O retry automático do Riverpod
  3 fica desligado (`retry: (_, _) => null` no `ProviderScope`), pois o backoff é da fila.
- **Alternativas**: riverpod_generator (mais build_runner e mais tempo de build, sem ganho aqui).

## 10. Migrations (drift)

- **Decisão**: v1 = schema base (pedidos, itens, fila, clientes, produtos). v2 = evolução real
  para conflitos e backoff: `orders.server_snapshot`, `orders.sync_error`,
  `sync_queue.next_attempt_at`. As fases de implementação seguem essa ordem (v1 é commitado antes
  de existir conflito), então a migração é real e não artificial. Esquemas exportados com
  `dart run drift_dev make-migrations` para `drift_schemas/`, `stepByStep` no `onUpgrade` e teste
  com `SchemaVerifier` inserindo dados v1 e validando após migrar.
- **Alternativas**: `destructiveFallback` (apagaria pedidos: viola o princípio II).

## 11. Conectividade

- **Decisão**: `connectivity_plus` é só um gatilho (transição para "com interface de rede"); a
  verdade é o resultado da requisição. Falha de rede cai no backoff, com teto de 30 s: o aviso de
  conectividade pode não chegar (o Simulador iOS não acompanha a rede do Mac; VPN e portal
  cativo também enganam), e o envio ainda precisa retomar em até ~30 s (SC-003). Por isso o
  envio da fila nunca é bloqueado pelo aviso de "sem rede": tenta, falha na hora e o `Timer`
  reagenda. Custo: uma tentativa a cada 30 s offline com pendências.
- **Alternativas**: ping periódico (gasto de bateria e dependência extra).

## 12. Dinheiro e datas

- **Decisão**: valores em centavos (`int`), convertidos dos textos `"18.90"` da API; formatação
  pt-BR (R$ e dd/MM/aaaa) com helper próprio, sem `intl`. Datas em UTC no banco.
- **Motivo**: evita erro de ponto flutuante e uma dependência só para formatar.

## 13. Interpretações registradas para o README

- Recusa por dado inválido (422/403/404) aparece como "pendente" com aviso e motivo; a spec define
  só três indicadores (sincronizado, pendente, conflito).
- Total offline é estimado enquanto `sync_status != synced`; depois vale o total do servidor.
- Criação duplicada por resposta perdida é limitação aceita da API (sem idempotency key).
- A chave expira em 5 dias; depois disso o login falha com 401 (E16). Como `ApiError` não tem
  campo de código, o app exibe a `message` do servidor; resolver exige nova chave e novo build.
- Exclusão de pedidos, CRUD de clientes/produtos/usuários e sync em segundo plano: fora de escopo.
