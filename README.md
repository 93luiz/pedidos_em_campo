# Pedidos em Campo

App Flutter offline-first para vendedores em campo, desenvolvido como desafio prático do
processo seletivo do Grupo Btz (Desenvolvedor Mobile Pleno).

O vendedor consulta, cria, edita e muda o status de pedidos mesmo sem internet. Cada alteração
é gravada no aparelho junto com uma pendência numa fila local, e a fila é enviada sozinha quando
a conexão volta. Conflitos de versão viram uma escolha explícita do vendedor; nada é descartado
em silêncio.

## Sumário

- [Requisitos atendidos](#requisitos-atendidos)
- [Como rodar](#como-rodar)
- [Arquitetura](#arquitetura)
- [Sincronização](#sincronização)
- [Decisões e trade-offs](#decisões-e-trade-offs)
- [Interpretações do enunciado](#interpretações-do-enunciado)
- [Testes](#testes)
- [Validação manual](#validação-manual)
- [Limitações e próximos passos](#limitações-e-próximos-passos)
- [Processo e uso de IA](#processo-e-uso-de-ia)

## Requisitos atendidos

| | Requisito | Onde |
|---|---|---|
| R1 | Login; token e API key em armazenamento seguro | `features/auth`, `core/storage/secure_store.dart` |
| R2 | 401 volta ao login sem perder dados nem fila | `core/network/unauthorized_interceptor.dart`, `SessionNotifier.expire()` |
| R3 | Lista paginada com carregando, erro e vazio | `OrdersListNotifier`, `OrdersListPage` |
| R4 | Criar, editar e mudar status | `OrderFormNotifier`, `OrdersRepository`, `allowedTransitions` |
| R5 | Offline: lista do SQLite, escrita local | drift; a UI só lê do banco |
| R6 | Fila enviada automaticamente | `SyncProcessor`, `SyncTrigger` |
| R7 | Indicador sincronizado · pendente · conflito | `SyncBadge` |
| R8 | 409: "manter a minha" ou "usar a do servidor" | `ConflictPage`, `OrdersRepository.resolve*` |
| R9 | Riverpod para estado e DI | providers declarados à mão, sem codegen |
| R10 | 2 versões de migration | schema v1 → v2, `test/core/database/migration_test.dart` |
| R11 | Testes de Notifier e Repository | 114 testes, ver [Testes](#testes) |
| R12 | README | este arquivo |

## Como rodar

**Pré-requisitos:** Flutter 3.50.x / Dart 3.14 e um emulador Android ou simulador iOS.

### 1. Gerar a API key

```bash
curl -s -X POST https://ws-teste-mobile.grupobtz.com.br/api/v1/candidate/key \
  -H 'Content-Type: application/json' \
  -d '{"cpf":"<CPF>","password":"<SENHA_DO_EMAIL>"}'
```

Guarde o campo `data.key`. A chave expira em 5 dias.

### 2. Configurar o build

```bash
cp env.json.dist env.json   # env.json está no .gitignore
```

Preencha `API_KEY` (e `API_BASE_URL`, se mudar). A chave entra **só no build**: o app nunca a
exibe nem pede. Sem ela, o app abre na tela "App não configurado".

### 3. Preparar os dados na API

Cadastre 1 admin e 1 vendedor, depois clientes e produtos. Os comandos `curl` estão em
[`specs/001-pedidos-offline/quickstart.md`](specs/001-pedidos-offline/quickstart.md#1-preparar-a-api-uma-vez).
Os pedidos podem ser criados pelo próprio app.

### 4. Executar

```bash
flutter pub get
dart run build_runner build
flutter run --dart-define-from-file=env.json
```

No VS Code, o `.vscode/launch.json` já passa `--dart-define-from-file=env.json` (F5).

### Qualidade

```bash
dart format .
flutter analyze   # sem avisos
flutter test      # 114 testes, incluindo a migração v1 → v2
```

Após mudar tabelas: `dart run build_runner build` e `dart run drift_dev make-migrations`.

## Arquitetura

Organização por feature, cada uma com `data`, `domain` e `presentation`, e um `core` transversal.

```text
lib/
├── main.dart, app.dart          bootstrap (chave → secure storage), MaterialApp.router
├── core/
│   ├── config/                  AppConfig (dart-define)
│   ├── network/                 dio, interceptors, ApiFailure, envelope, paginação
│   ├── database/                AppDatabase (drift), tabelas, migração v1 → v2
│   ├── storage/                 SecureStore (api_key, session)
│   ├── connectivity/            gatilho "ficou online"
│   ├── router/                  go_router + redirect pela sessão
│   ├── theme/, utils/, widgets/ tema, dinheiro/datas, seletor genérico
└── features/
    ├── auth/                    login, sessão, 401
    ├── customers/, products/    catálogo baixado e seletores com busca local
    ├── orders/                  lista, detalhe, formulário, conflito
    └── sync/                    fila (DAO), processador, backoff, gatilhos
```

### Fluxo de dados

```mermaid
flowchart LR
    UI[Telas] -->|observa| N[Notifiers / StreamProviders]
    N -->|lê streams| DB[(SQLite · drift)]
    N -->|escreve| R[OrdersRepository]
    R -->|pedido + itens + fila<br/>na mesma transação| DB
    T[SyncTrigger] -->|run| P[SyncProcessor]
    P -->|lê fila / grava resposta| DB
    P -->|POST · PUT · PATCH| API[(API)]
    R -->|páginas, detalhe| API
```

- **A UI lê só do banco.** A API alimenta o banco (páginas, detalhe, catálogo) e recebe a fila.
  A lista é um `Stream` do drift; quando o servidor responde, o banco muda e a tela acompanha.
- **Riverpod sem codegen:** `Provider` para dependências (banco, dio, APIs, DAOs, repositórios),
  `Notifier` para estado de tela e sessão, `StreamProvider` para leituras do banco. Nos testes,
  as dependências são trocadas com `overrides`.
- **Sessão:** `SessionNotifier` (`unknown` → `authenticated` / `unauthenticated(motivo)`);
  o `go_router` redireciona a partir dele.

### Banco

| Tabela | Papel |
|---|---|
| `orders` | id local (uuid v4) + `server_uuid`, dados desnormalizados do cliente, `server_version`, `sync_status`, `items_loaded`; v2: `server_snapshot`, `sync_error` |
| `order_items` | itens com nome e preço gravados na hora (cascade com o pedido) |
| `sync_queue` | uma linha por intenção (`create`, `update`, `status`), payload JSON, `attempts`, `last_error`; v2: `next_attempt_at` |
| `customers`, `products` | espelho do catálogo (produtos inativos ficam guardados, mas não são selecionáveis) |

Detalhes em [`data-model.md`](specs/001-pedidos-offline/data-model.md).

## Sincronização

```text
            escrita local
 synced ─────────────────────▶ pending ──(última entrada aceita)──▶ synced
                                 │  ▲
                        409      │  │ "manter a minha"
                                 ▼  │
                              conflict ──("usar a do servidor")──▶ synced

 pending + recusa (422/403/404): retido com motivo; "Corrigir" ou "Descartar alteração"
```

**Produtor (`OrdersRepository`):** pedido, itens e entrada da fila na mesma transação. Editar um
pedido cuja última entrada `create`/`update` ainda não foi tentada reescreve o payload dela, em vez
de enfileirar outra; editar um pedido criado offline e ainda não enviado vira um único `POST`.

**Consumidor (`SyncProcessor`):** uma rodada por vez. Envia a primeira entrada de cada pedido, em
ordem; a próxima do mesmo pedido só sai depois que a anterior é aceita. A `version` vem de
`orders.server_version` no momento do envio, por isso `create → status` funciona em cadeia.

| Resposta | O que acontece |
|---|---|
| 2xx | Grava a resposta e apaga a entrada na mesma transação. Com mais entradas do pedido na fila, grava só `server_uuid` e versão (a tela continua com o conteúdo local) |
| Sem rede, 429 | Backoff e encerra a rodada |
| 5xx | Backoff só daquele pedido; os outros seguem |
| 401 | Para; o interceptor apaga só o token e leva ao login. Fila e pedido intactos, a tentativa não conta |
| 409 | Busca o pedido (`GET /orders/{uuid}`), guarda o snapshot e marca conflito |
| 422 / 403 / 404 | Retém só aquele pedido com o motivo (`sync_error`) |

**Backoff:** `min(2^tentativas × 2 s, 300 s)` + até 20% de jitter; 429 usa `Retry-After`.
Falha de rede espera no máximo 30 s, para o envio retomar sozinho mesmo quando o aviso de
conectividade não chega (o Simulador iOS, por exemplo, não percebe a rede do Mac caindo ou
voltando).

**Quando roda:** ao entrar ou abrir o app, a cada pendência nova, ao voltar ao primeiro plano,
quando a conexão volta e quando vence o próximo `next_attempt_at`. Também há "Tentar agora".
O aviso de conectividade só acelera: o envio nunca é bloqueado por ele, porque pode estar errado
(o Simulador iOS fica preso em "sem rede" depois que a rede do Mac volta).

Contrato completo em [`contracts/sync-queue.md`](specs/001-pedidos-offline/contracts/sync-queue.md).

## Decisões e trade-offs

- **API key embutida no binário.** Vem de `--dart-define-from-file=env.json`, é copiada para o
  secure storage no primeiro boot e nunca aparece no app. **Trade-off:** pode ser extraída do
  binário por engenharia reversa. É aceitável aqui porque a chave identifica o candidato (não o
  vendedor) e expira em 5 dias; em produção, um backend intermediário guardaria a chave e o app
  só teria o token do usuário. Uma tela para digitar a chave foi descartada para ela nunca ficar
  exposta ao usuário.
- **Id local + `server_uuid`.** O swagger mostra que o servidor gera o uuid do pedido. Pedidos
  criados offline têm um uuid v4 local e imutável (a fila e as rotas usam ele); o uuid do
  servidor é gravado quando a criação é aceita.
- **Fila em tabela própria, com coalescência.** Durável (sobrevive a fechar o app), ordenada pelo
  `id` e gravada na mesma transação do pedido. Reescrever entradas não tentadas evita requisições
  e duplicatas; a regra "não tentada" (`attempts = 0`, incrementado antes do envio) evita corrida
  com um envio em andamento.
- **Conflito com snapshot.** O corpo do 409 não traz a versão do servidor, então o app a busca e
  guarda. "Manter a minha" reescreve a fila com o estado final local sobre a versão do snapshot
  (refazendo as mudanças de status, se houver); "usar a do servidor" aplica o snapshot e apaga a
  fila. Merge campo a campo ficou de fora (complexo para o esforço alvo).
- **401 apaga só o token.** Banco, fila e API key ficam. A sessão local também expira sozinha
  (o token dura 6 h, sem refresh): ao abrir o app, um token vencido leva ao login com o motivo.
- **Lista com limite crescente e varredura por janela.** O drift mostra até N pedidos; ao chegar
  ao fim, o app primeiro mostra mais do banco e só então busca a próxima página. Pedidos
  pendentes ou em conflito nunca são sobrescritos por uma página. Pedidos sincronizados que
  sumiram do servidor são removidos olhando só o intervalo de `created_at` que a página cobre,
  sem precisar baixar tudo.
- **Backoff zerado quando a conexão volta, e teto de 30 s para falha de rede.** O intervalo
  acumulado offline não deve atrasar o envio (meta: primeira pendência em até 30 s após
  reconectar). Como o aviso de conectividade nem sempre chega, falhas de rede tentam de novo em
  no máximo 30 s; 5xx e 429 mantêm o teto de 5 min para não sobrecarregar o servidor.
- **Dinheiro em centavos (`int`)** e datas em UTC; formatação pt-BR própria, sem `intl`.
- **Migração real.** v1 (tabelas base) foi entregue antes da sincronização; v2 adiciona as colunas
  de conflito, recusa e backoff com `addColumn` via `stepByStep`. Sem `destructiveFallback`:
  apagaria pedidos.
- **Dependências:** só as do plano. Sem `riverpod_generator` (mais build sem ganho aqui), sem
  `intl`, sem workmanager (envio em segundo plano ficou fora de escopo).

## Interpretações do enunciado

- **Recusa por dado inválido** (ex.: produto desativado) aparece como "pendente" com o aviso
  "Precisa de atenção" e o motivo; o enunciado define só três indicadores. O vendedor corrige ou
  descarta; os outros pedidos continuam sincronizando.
- **Corrigir um pedido recusado** é permitido mesmo que o status local já seja "enviado" (ex.:
  criado e enviado offline, e a criação foi recusada): a correção reescreve a criação retida e o
  envio do status vem depois.
- **Total offline é estimado** com os preços salvos no aparelho e marcado como "estimado"; após a
  sincronização vale o total do servidor.
- **Editar exige os itens no aparelho.** Pedidos baixados pela lista vêm sem itens; o detalhe os
  baixa quando há conexão. Sem itens, o app explica que é preciso conectar uma vez.
- **Admin** vê todos os pedidos do candidato (é o que a API devolve) e é o único que fatura.
  Vendedor dono ou admin enviam um rascunho.
- **Vários usuários no aparelho:** cada pedido baixado ou criado pertence ao usuário logado, e as
  pendências de um usuário nunca são enviadas com a sessão de outro.
- **Logout** avisa quantos pedidos têm pendências e não apaga nada.
- **Criação duplicada** por resposta perdida (o servidor aceitou, mas a resposta não chegou) é
  limitação da API, que não tem chave de idempotência.
- **Chave expirada** (5 dias): o login falha com a mensagem do servidor (401 E16); resolver exige
  nova chave e novo build.
- **Fora de escopo:** exclusão de pedidos, CRUD de clientes, produtos e usuários no app (são
  cadastrados direto na API) e sincronização com o app fechado.

## Testes

114 testes (`flutter test`), com o ID do requisito no nome (ex.: `R2: 401 preserva fila e pedidos e encerra a rodada`).
Banco em memória (`NativeDatabase.memory()`), API simulada com `mocktail` ou com o dio real
respondendo por um adapter falso.

| Alvo | Arquivo | Destaques |
|---|---|---|
| Migração v1 → v2 | `core/database/migration_test.dart` | dados da v1 preservados, colunas novas nulas, schema igual ao criado do zero (`SchemaVerifier`) |
| `SyncProcessor` | `features/sync/sync_processor_test.dart` | ordem por pedido, versão em cadeia, backoff, 401 com o dio real (só o token some), 409 com snapshot, 422/404 retêm só o pedido, outro usuário ignorado, single-flight |
| `OrdersRepository` | `features/orders/orders_repository_{read,write,sync_error,conflict}_test.dart` | transação pedido + fila (rollback), coalescência, página não sobrescreve pendente, varredura por janela, corrigir/descartar, as duas escolhas do conflito |
| Notifiers | `orders_list_notifier_test.dart`, `order_form_notifier_test.dart`, `session_notifier_test.dart` | banco antes da API, fim da paginação, erro de página com nova tentativa, offline; validações do formulário; login, 429, expiração |
| Rede e sessão | `core/network/interceptors_test.dart`, `features/auth/auth_repository_test.dart` | headers, 401 do login × 401 das demais rotas, mapeamento de erros, sessão vencida no boot |
| Outros | `backoff`, `sync_trigger`, `order_status`, `redirect`, `money`, `catalog_repository`, `app_database`, `order_form_page` | |

**Fora dos testes automatizados:** a maior parte das telas (só o formulário tem teste de widget;
um teste da tela de conflito travava com o drift dentro do ambiente de widgets e foi removido) e
parte dos gatilhos do `SyncTrigger` (volta da conexão, ciclo de vida), cobertos pela validação
manual. O teste do gatilho cobre o caso em que o sistema diz "sem rede" sem razão: a fila é
tentada e reagendada mesmo assim.

## Validação manual

Roteiro em [`quickstart.md`, seção 5](specs/001-pedidos-offline/quickstart.md#5-validação-manual-emulador-incluindo-modo-avião):
login, lista offline e paginada, criar/editar/enviar em modo avião, envio automático ao
reconectar, conflito (as duas escolhas e o caso só "usar a do servidor"), sessão expirada com
pendências, recusa por produto desativado, perfil admin e desempenho com 100+ pedidos.

Executado no **Simulador iOS**, com a perda de rede simulada desligando o Wi-Fi do Mac.

| # | Cenário | Resultado |
|---|---|---|
| 1 | Entrar como vendedor; reabrir offline entra direto | ✅ |
| 2 | Senha errada repetida; mensagem e espera do 429 | ✅ |
| 3 | Offline: abrir a lista e rolar até o fim | ✅ |
| 4 | Online: rolar até o fim, nova página, para sem erro | ✅ |
| 5 | Offline: criar, editar e enviar; "pendente" e total "estimado" após fechar o app | ✅ |
| 6 | Reconectar sem tocar no app; vira "sincronizado" | ✅ |
| 7 | Conflito (pedido alterado no servidor): as duas escolhas | ✅ |
| 8 | Conflito com pedido já fora de rascunho no servidor: só "usar a do servidor" | ✅ |
| 9 | Sessão expirada com pendências: login com motivo, nada perdido, envio após entrar | ✅ |
| 10 | Produto desativado no servidor: pedido mostra o motivo, os outros sincronizam | ✅ |
| 11 | Admin vê todos os pedidos e fatura | ✅ |
| 12 | 100+ pedidos, lista rápida offline e rolagem fluida | ✅ observado (ver nota) |

O teste no simulador revelou dois problemas, corrigidos antes deste registro: o envio dependia
do aviso de conectividade (que no simulador fica preso em "sem rede") e uma falha de rede longa
podia esperar até 5 min.

**Nota sobre o cenário 12:** executado no Simulador iOS em modo debug, com 100+ pedidos simulados
(mock, sem criá-los no servidor). O desempenho **não foi medido** (sem build `--profile`, que não
roda no simulador, nem DevTools): a abertura da lista e a rolagem foram apenas observadas e
consideradas aceitáveis. A meta de ≤ 1 s do SC-005 continua sem medição formal.

## Limitações e próximos passos

- Sem envio em segundo plano: a fila anda com o app aberto (ou ao voltar a ele).
- Sem idempotência na criação: resposta perdida pode duplicar um pedido.
- Conflito resolvido por versão inteira, sem merge campo a campo.
- Mais testes de widget (lista, detalhe, conflito) e testes de integração em dispositivo.
- Em produção: backend intermediário para a API key, refresh de token e observabilidade
  (erros de sincronização sem dados sensíveis).

## Processo e uso de IA

O Claude Code (Anthropic) foi usado como apoio em todas as etapas: redação dos artefatos de
especificação, implementação, testes e revisão. Não houve oportunidade de confirmar com o
recrutador se o uso era permitido; assumi que saber trabalhar com IA faz parte da atribuição de um
programador e escolhi um método que deixasse esse trabalho visível e verificável.

**Por que spec-driven development, e não vibe-coding.** Com o Spec Kit, nenhum código é escrito
antes de a especificação, o plano e as tarefas estarem definidos e aprovados. Isso exige saber
exatamente o que (e como) se quer construir, como se o trabalho fosse feito à mão: as regras de
negócio, o contrato da API, as decisões de arquitetura e os critérios de aceite vêm primeiro, e a
IA executa dentro desses limites. O resultado é revisável em cada etapa, em vez de um código
gerado por tentativa e erro.

Considero o método adequado porque ele exige o mesmo domínio de quem construiria o sistema à mão:
a IA acelera a execução, mas não substitui saber o que fazer e por quê. Ao mesmo tempo, mostra
que sei trabalhar com IA de forma estruturada e planejada, com verificação de qualidade em cada
etapa.

Cada etapa está versionada em `specs/001-pedidos-offline/` e no histórico do git:

1. **Constituição** (`.specify/memory/constitution.md`): princípios inegociáveis, como "a UI lê
   só do SQLite" e "nada é descartado sem escolha do vendedor".
2. **Especificação** (`spec.md`) e **esclarecimentos**: histórias de usuário, requisitos e
   critérios de sucesso, sem decisões técnicas.
3. **Plano** (`plan.md`, `research.md`, `data-model.md`, `contracts/`): decisões técnicas a
   partir do swagger real da API.
4. **Tarefas** (`tasks.md`) e **análise de consistência**: 84 tarefas pequenas, cada uma
   verificável; inconsistências entre os artefatos corrigidas antes de implementar.
5. **Implementação em fases**, uma por história de usuário, com `dart format`,
   `flutter analyze`, `flutter test` e um commit ao fim de cada fase. Quando um comportamento
   mudou durante a implementação (ex.: backoff de falha de rede), a especificação foi
   atualizada antes do código.

As decisões de produto e de arquitetura, o escopo e as validações foram conduzidos e aprovados por
mim ao longo do processo. A arquitetura foi definida e ajustada nas etapas de planejamento, antes
do código; as poucas mudanças de comportamento durante a implementação, como as duas correções de
sincronização reveladas pelo teste manual, passaram antes pela especificação.
