# Prompts do Spec Kit — Pedidos em Campo

Cole cada prompt no Claude Code, **na ordem**, revisando o resultado de cada
etapa antes de seguir. Fonte dos requisitos: `REQUISITOS.md` (R1–R12).

Regra do Spec Kit: `specify` descreve **o quê e por quê** (sem tecnologia);
a stack só entra no `plan`.

---

## 0. Antes de começar

1. Gere a API key e cadastre 1 admin, 1 vendedor, alguns clientes e produtos.
2. Salve o JSON do Swagger em `docs/api-swagger.json` (o Claude Code precisa lê-lo
   para não supor formatos). Se o endereço do JSON não for óbvio, abra o Swagger
   no navegador e procure o link do arquivo de definição.
3. Faça commit antes de rodar `specify init`, para ver no `git diff` o que ele alterou.

---

## 1. `/speckit-constitution`

```
Crie a constituição do projeto "Pedidos em Campo" (app Flutter para desafio técnico,
prazo curto de 6 a 8 horas de esforço). Escreva em português do Brasil. Princípios:

1. Offline-first: a interface lê SOMENTE do banco local (SQLite). A API apenas alimenta
   o banco e recebe a fila de sincronização.
2. Nunca perder dados do usuário: erro 401 ou logout jamais apaga o banco nem a fila
   de pendências. Toda escrita do usuário e o item correspondente da fila são gravados
   na mesma transação.
3. Segredos: API key e token ficam apenas em armazenamento seguro e nunca são
   versionados nem aparecem em logs.
4. Arquitetura: Riverpod para estado e injeção de dependência; organização por
   feature com camadas data, domain e presentation; sem lógica de negócio em widgets.
5. Testes: pelo menos um Notifier e um Repository testados; migrations testadas com
   dados; testes nomeados com o ID do requisito (ex.: "R2: ...").
6. Simplicidade e escopo: priorizar os requisitos obrigatórios; nenhuma dependência
   sem justificativa; decisões e interpretações do enunciado registradas no README.
7. Qualidade: toda tela que carrega dados trata carregando, erro e vazio;
   `flutter analyze` sem avisos; textos de interface em pt-BR.
```

---

## 2. `/speckit-specify`

```
Escreva a especificação (apenas o quê e o porquê, sem tecnologia) do app "Pedidos em
Campo". Em português do Brasil. Contexto: vendedores visitam clientes em regiões com
internet instável e precisam consultar, criar e editar pedidos mesmo sem conexão, com
sincronização automática quando a internet volta. Leia @REQUISITOS.md e
@docs/api-swagger.json.

Histórias de usuário (vendedor), por prioridade:

P1 — Entrar no app e manter a sessão (R1, R2)
  Login com usuário do app; sessão expirada (401) leva ao login sem perder pedidos
  nem pendências; após novo login, o trabalho continua de onde parou.

P1 — Consultar pedidos, com ou sem internet (R3, R5, R7)
  Lista paginada com rolagem infinita; estados de carregamento, erro e vazio; cada
  pedido mostra sua situação: sincronizado, pendente ou em conflito.

P1 — Criar, editar e mudar o status de pedidos (R4, R5)
  Pedido com cliente, itens e observação; tudo funciona offline e fica salvo
  localmente; clientes e produtos são apenas selecionados (somente leitura).

P2 — Sincronização automática (R6)
  Ao voltar a conexão, as pendências são enviadas sozinhas e na ordem correta; falhas
  temporárias não perdem dados.

P2 — Resolver conflitos (R8)
  Quando o servidor recusa por conflito (409), o vendedor escolhe entre "manter a
  minha" ou "usar a do servidor", e o pedido volta a ficar sincronizado.

Cubra casos de borda: pedido criado offline e editado antes de sincronizar; sessão
expirando no meio da sincronização; conflito com várias pendências do mesmo pedido;
app fechado com pendências; falhas repetidas de envio.

Fora de escopo (a confirmar): cadastro de clientes, produtos e usuários dentro do app.
Requisitos R9–R12 (Riverpod, migrations, testes, README) são técnicos e entram no plano.
Não invente campos da API: marque como [NEEDS CLARIFICATION] o que não estiver no Swagger.
```

---

## 3. `/speckit-clarify`

```
Resolva as pendências da spec consultando @docs/api-swagger.json sempre que possível.
Só me pergunte o que o Swagger não responder. Em especial: campos e status do pedido,
paginação de GET /orders, o que dispara o 409 e como reenviar "manter a minha",
se o uuid pode ser gerado no cliente, e tempo de vida do token. Registre cada
interpretação adotada na spec (elas irão para o README).
```

---

## 4. `/speckit-plan`

```
Plano técnico, em português do Brasil. Leia @docs/api-swagger.json para o contrato.

Stack: Flutter (versão atual instalada), Dart, flutter_riverpod (Notifier/AsyncNotifier,
sem code generation de providers), drift (+ drift_flutter, drift_dev, build_runner) para
SQLite, dio com interceptors (X-Api-Key, Authorization Bearer e tratamento de 401),
flutter_secure_storage, connectivity_plus, go_router com redirect por autenticação,
uuid, mocktail e flutter_test.

Arquitetura: por feature (auth, orders, sync, customers, products) com data/domain/
presentation; core com config, network, database, storage, connectivity, router, theme.

Dados (drift): tabelas orders (com sync_status: synced|pending|conflict, versão do
servidor), order_items e sync_queue (order_uuid, operation, payload JSON, attempts,
last_error, created_at). schemaVersion 1 = schema base; versão 2 = evolução real
(ex.: colunas para conflito/versão do servidor), com teste de migração v1→v2.
A API gera o uuid do pedido na criação: pedidos criados offline usam id local, o uuid
do servidor é gravado após a criação e a fila referencia o id local.

Sync: processador que roda ao detectar conexão e ao abrir o app, em ordem por pedido,
com retry e backoff; 409 marca conflict e preserva a fila; 401 limpa só o token.

API key: definida só antes do build, via --dart-define-from-file=env.json (no
.gitignore). Nunca aparece nem é editável no app; o vendedor informa apenas e-mail e
senha. Registre no README o trade-off de a chave ir embutida no binário.

Estratégia de testes: Notifier de pedidos, OrdersRepository, processador da fila e
migração v1→v2 (banco em memória).
Gere também quickstart.md com como rodar. Mantenha o plano enxuto.
```

---

## 5. `/speckit-tasks`

```
Gere as tarefas em português do Brasil, organizadas por fases: Setup, Fundação (banco,
rede, secure storage, router), depois uma fase por história de usuário (P1 antes de
P2), e Fechamento (README, revisão, teste manual em modo avião). Inclua tarefas de teste
junto de cada história, com o ID do requisito no nome (R2, R5, R8...). Cada tarefa
deve ser pequena e verificável com `flutter analyze` e `flutter test`.
```

---

## 6. `/speckit-analyze` e `/speckit-implement`

```
/speckit-analyze
```

Corrija as inconsistências apontadas e só então implemente **por fase**, não tudo de uma vez:

```
/speckit-implement Execute somente a fase "Setup" e a fase "Fundação" do tasks.md.
Ao terminar, rode dart format, flutter analyze e flutter test, e me mostre o resultado.
```

Repita para cada história de usuário (uma por vez), com commit ao fim de cada fase.

---

## 7. Ao terminar

- Preencha o `README.md` a partir do `plan.md` e das interpretações registradas na spec.
- Confira o histórico do git: nenhuma API key, senha ou token versionado.
- Teste manualmente em modo avião: criar, editar, fechar o app, reabrir, reconectar.
