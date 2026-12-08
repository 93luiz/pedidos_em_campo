# Tasks: Pedidos em Campo — pedidos offline com sincronização

**Input**: `specs/001-pedidos-offline/` (plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md)

**Prerequisites**: plan.md, spec.md, data-model.md, contracts/api.md, contracts/sync-queue.md

**Tests**: pedidos pelo usuário e pela constituição (princípio V). Nomes de teste carregam o ID
do requisito (ex.: `R2: 401 preserva a fila`). Escreva o teste da história antes da
implementação e confirme que falha.

**Organization**: por história de usuário; cada fase termina com `dart format .`,
`flutter analyze`, `flutter test` e um commit pequeno (CLAUDE.md).

## Formato: `[ID] [P?] [Story] Descrição`

- **[P]**: pode rodar em paralelo (arquivos diferentes, sem dependência de tarefa incompleta)
- **[USn]**: história da spec (US1 sessão, US2 lista, US3 criar/editar, US4 sync, US5 conflito)
- Caminhos relativos à raiz do repositório (`lib/`, `test/`), conforme plan.md

---

## Phase 1: Setup

**Purpose**: dependências, configuração de build e limpeza do template

- [X] T001 Adicionar dependências com `flutter pub add` em `pubspec.yaml`: flutter_riverpod, drift, drift_flutter, dio, flutter_secure_storage, connectivity_plus, go_router, uuid; dev: drift_dev, build_runner, mocktail (research.md §9–§11)
- [X] T002 [P] Criar `build.yaml` com `drift_dev` apontando o banco `app_database` para `lib/core/database/app_database.dart` e esquemas em `drift_schemas/` (research.md §10)
- [X] T003 [P] Criar `env.json.dist` versionado com `API_BASE_URL` e `API_KEY` de exemplo (placeholders, sem segredo) conforme quickstart.md §2
- [X] T004 [P] Endurecer `analysis_options.yaml`: `avoid_print`, `prefer_const_constructors`, `prefer_const_declarations`, `prefer_final_locals`; excluir `**/*.g.dart`
- [X] T005 Substituir o contador do template por um `main` mínimo com `ProviderScope` em `lib/main.dart` e remover `test/widget_test.dart`

**Checkpoint**: `flutter pub get`, `flutter analyze` e `flutter test` passam (sem testes ainda).

---

## Phase 2: Fundação (banco, rede, secure storage, router)

**Purpose**: infraestrutura que bloqueia todas as histórias

**⚠️ CRITICAL**: nenhuma história começa antes desta fase

### Config e utilitários

- [X] T006 [P] Criar `AppConfig` (`API_BASE_URL`, `API_KEY` via `String.fromEnvironment`, `isConfigured`) em `lib/core/config/app_config.dart`
- [X] T007 [P] Criar helpers de dinheiro e data (texto `"18.90"` ↔ centavos, `R$ 1.234,56`, `dd/MM/aaaa`, ISO 8601 → UTC) em `lib/core/utils/money.dart` (research.md §12)
- [X] T008 Testar os helpers em `test/core/utils/money_test.dart` (`R4: "18.90" vira 1890 centavos`, `R4: formata R$ em pt-BR`)

### Secure storage

- [X] T009 [P] Criar `SecureStore` (ler/gravar `api_key`; ler/gravar/apagar `session` como JSON) e `secureStoreProvider` em `lib/core/storage/secure_store.dart` (data-model.md, "Fora do banco")

### Rede

- [X] T010 [P] Criar `ApiFailure` sealed e `mapDioException` conforme a tabela de erros de `contracts/api.md` (inclui `Retry-After` no 429) em `lib/core/network/api_failure.dart`
- [X] T011 [P] Criar parser de envelope (`data`, `meta` → `PageMeta{currentPage, lastPage}`) em `lib/core/network/api_envelope.dart`
- [X] T012 Criar `ApiKeyInterceptor` e `AuthInterceptor` (lêem do `SecureStore`) em `lib/core/network/interceptors.dart`
- [X] T013 Criar `UnauthorizedInterceptor` com callback `onUnauthorized`, ignorando `/auth/login`, em `lib/core/network/unauthorized_interceptor.dart`
- [X] T014 Criar `dioProvider` (base `API_BASE_URL/api/v1`, timeouts, os três interceptors, sem `LogInterceptor`) em `lib/core/network/dio_provider.dart`
- [X] T015 Testar interceptors com `Dio` + adapter fake em `test/core/network/interceptors_test.dart` (`R1: X-Api-Key em toda requisição`, `R1: Bearer só com sessão`, `R2: 401 fora do login chama onUnauthorized`, `R1: 401 no login não expira a sessão`)

### Banco (schema v1)

- [X] T016 [P] Criar tabelas `Customers` e `Products` em `lib/core/database/tables/catalog_tables.dart` com data-model.md `customers.uuid`, `customers.name`, `customers.document`, `customers.city`, `customers.state`, `customers.phone`, `products.uuid`, `products.sku`, `products.name`, `products.unit`, `products.price_cents`, `products.active`
- [X] T017 [P] Criar tabelas `Orders` e `OrderItems` (só colunas v1) em `lib/core/database/tables/order_tables.dart` com data-model.md `orders.id`, `orders.server_uuid`, `orders.user_uuid`, `orders.customer_uuid`, `orders.customer_name`, `orders.customer_document`, `orders.seller_uuid`, `orders.seller_name`, `orders.status`, `orders.notes`, `orders.total_cents`, `orders.server_version`, `orders.sync_status`, `orders.items_loaded`, `orders.created_at`, `orders.updated_at`, `order_items.id`, `order_items.order_id` (cascade), `order_items.position`, `order_items.product_uuid`, `order_items.product_name`, `order_items.quantity`, `order_items.unit_price_cents`, `order_items.total_cents`; `UNIQUE(user_uuid, server_uuid)` e índice `(user_uuid, created_at)`
- [X] T018 [P] Criar tabela `SyncQueue` (só colunas v1) em `lib/core/database/tables/sync_queue_table.dart` com data-model.md `sync_queue.id`, `sync_queue.order_id`, `sync_queue.user_uuid`, `sync_queue.operation`, `sync_queue.payload`, `sync_queue.attempts`, `sync_queue.last_error`, `sync_queue.created_at`
- [X] T019 Criar `AppDatabase` (`schemaVersion` 1, `onCreate`, `PRAGMA foreign_keys = ON` no `beforeOpen`, `driftDatabase` do drift_flutter) e `appDatabaseProvider` em `lib/core/database/app_database.dart`; rodar `build_runner` e `dart run drift_dev make-migrations` para gerar `drift_schemas/app_database/drift_schema_v1.json`
- [X] T020 Criar helper de banco em memória (`NativeDatabase.memory()`) e fixtures JSON da API em `test/helpers/test_database.dart` e `test/helpers/fixtures.dart`
- [X] T021 Testar o schema v1 em `test/core/database/app_database_test.dart` (`R10: schema v1 cria todas as tabelas`, `R5: apagar pedido apaga itens em cascata`)

### Conectividade, tema e router

- [X] T022 [P] Criar `ConnectivityService` (stream de transições para online, `isOnline`) e provider em `lib/core/connectivity/connectivity_service.dart` (research.md §11)
- [X] T023 [P] Criar `AppTheme` (Material 3, cores e tipografia) em `lib/core/theme/app_theme.dart`
- [X] T024 [P] Criar `AppUser`, `Session` e `SessionState` (`unknown`, `authenticated(user)`, `unauthenticated(reason)`) em `lib/features/auth/domain/session.dart`
- [X] T025 Criar `app_router.dart` com as rotas do plan.md (telas provisórias) e função pura `redirectFor(SessionState, location)` em `lib/core/router/app_router.dart`
- [X] T026 Testar o redirect em `test/core/router/redirect_test.dart` (`R1: sem sessão vai para /login`, `R1: autenticado em /login vai para /pedidos`, `R2: sessão expirada leva ao login com motivo`)
- [X] T027 Criar `App` (`MaterialApp.router`, tema, `ProviderScope` com `retry` desligado) e bootstrap (copiar `API_KEY` para o `SecureStore` se ausente ou diferente; tela "App não configurado" sem chave) em `lib/app.dart` e `lib/main.dart`

**Checkpoint**: app abre na tela de login provisória; analyze e testes passam; commit `feat: fundação (banco v1, rede, storage, router)`.

---

## Phase 3: User Story 1 — Entrar no app e manter a sessão (P1) 🎯 MVP

**Goal**: login com e-mail e senha, sessão guardada com segurança, 401 volta ao login sem perder dados.

**Independent Test**: entrar; reabrir offline e cair na lista; forçar expiração e confirmar que banco e fila continuam intactos.

### Testes da US1

- [X] T028 [P] [US1] Testar `AuthRepository` em `test/features/auth/auth_repository_test.dart` (`R1: login grava sessão no secure storage`, `R1: sessão válida no boot entra mesmo offline`, `R2: sessão vencida no boot é apagada`, `R1: logout falhando na API ainda apaga a sessão`)
- [X] T029 [P] [US1] Testar `SessionNotifier` em `test/features/auth/session_notifier_test.dart` (`R1: credenciais inválidas mostram a mensagem do servidor`, `R1: 429 informa o tempo de espera`, `R2: expire limpa só a sessão e preserva pedidos e fila` usando banco em memória com linhas em `orders` e `sync_queue`)

### Implementação da US1

- [X] T030 [P] [US1] Criar `AuthApi` (`login`, `logout`) em `lib/features/auth/data/auth_api.dart` conforme `contracts/api.md`
- [X] T031 [US1] Criar `AuthRepository` (login → grava sessão; `restore` com relógio injetável checando `expires_at`; logout de melhor esforço) em `lib/features/auth/data/auth_repository.dart`
- [X] T032 [US1] Criar `SessionNotifier` e `sessionProvider` (`login`, `logout`, `expire`) em `lib/features/auth/presentation/session_notifier.dart` e ligar `onUnauthorized` → `expire()` em `lib/core/network/dio_provider.dart`, lendo `sessionProvider.notifier` só dentro do callback para não criar ciclo `dio → session → auth → dio`
- [X] T033 [US1] Criar `LoginPage` (e-mail, senha, validação, carregando, mensagens pt-BR, motivo vindo do redirect, espera do 429) em `lib/features/auth/presentation/login_page.dart`
- [X] T034 [US1] Ligar `refreshListenable` do router ao `sessionProvider` e trocar a tela provisória de login pela real em `lib/core/router/app_router.dart`

**Checkpoint**: US1 funciona sozinha; commit `feat: login e sessão`.

---

## Phase 4: User Story 2 — Consultar pedidos com ou sem internet (P1)

**Goal**: lista paginada vinda do SQLite, com indicador de sync, detalhe com itens e catálogo baixado.

**Independent Test**: com pedidos baixados, ativar modo avião, abrir e rolar até o fim; conferir carregando, erro, vazio e o indicador.

### Testes da US2

- [X] T035 [P] [US2] Testar catálogo em `test/features/customers/catalog_repository_test.dart` (`R5: clientes e produtos são substituídos em transação`, `R5: produtos inativos ficam guardados`)
- [X] T036 [P] [US2] Testar a parte de leitura do `OrdersRepository` em `test/features/orders/orders_repository_read_test.dart` (`R5: página do servidor é gravada no banco`, `R5: refresh não sobrescreve pedido pending`, `R3: remove synced ausentes na janela da página`, `R5: nova versão do servidor marca itens para rebaixar`, `R5: detalhe grava itens e marca items_loaded`)
- [X] T037 [P] [US2] Testar `OrdersListNotifier` em `test/features/orders/orders_list_notifier_test.dart` (`R3: loadMore usa o banco antes da API`, `R3: para em last_page sem erro`, `R3: erro de página mantém os itens e permite tentar de novo`, `R3: lista vazia`, `R5: offline mostra pedidos salvos sem erro`)

### Implementação da US2

- [X] T038 [P] [US2] Criar `Customer`, `CustomersApi` (todas as páginas, `per_page=100`) e `CustomersRepository` (substituição em transação, `watchAll`) em `lib/features/customers/domain/customer.dart`, `lib/features/customers/data/customers_api.dart` e `lib/features/customers/data/customers_repository.dart`
- [X] T039 [P] [US2] Criar `Product`, `ProductsApi` e `ProductsRepository` (preço → data-model.md `products.price_cents`; `watchActive` filtrando data-model.md `products.active`) em `lib/features/products/domain/product.dart`, `lib/features/products/data/products_api.dart` e `lib/features/products/data/products_repository.dart`
- [X] T040 [P] [US2] Criar domínio de pedidos (`Order` com `isTotalEstimated`, `OrderItem`, `OrderStatus` com rótulos pt-BR para data-model.md `orders.status`, `SyncStatus` para data-model.md `orders.sync_status`) em `lib/features/orders/domain/`
- [X] T041 [US2] Criar mappers `OrderSummaryResource`/`OrderResource` → companions e domínio (centavos, UTC, `customer`/`seller` desnormalizados) em `lib/features/orders/data/mappers.dart`
- [X] T042 [US2] Criar `OrdersApi.list(page, perPage)` e `OrdersApi.show(uuid)` em `lib/features/orders/data/orders_api.dart`
- [X] T043 [US2] Criar `OrdersDao` (`watchOrders(userUuid, limit)`, `countOrders`, `watchOrderWithItems(id)`, `upsertServerPage` com as regras de research.md §6, `saveServerOrderWithItems`) em `lib/features/orders/data/orders_dao.dart`
- [X] T044 [US2] Criar `OrdersRepository` (`fetchPage`, `refreshFirstPage`, `loadDetail`) e `ordersRepositoryProvider` em `lib/features/orders/data/orders_repository.dart`
- [X] T045 [US2] Criar `OrdersListNotifier` (itens do stream, limite crescente, próxima página, `hasMore`, `isLoadingMore`, erro de página, `refresh`) em `lib/features/orders/presentation/orders_list_notifier.dart`
- [X] T046 [P] [US2] Criar `SyncBadge` (Sincronizado, Pendente, Em conflito) em `lib/features/orders/presentation/widgets/sync_badge.dart`
- [X] T047 [US2] Criar `OrdersListPage` (scroll infinito, pull-to-refresh, carregando/erro com "Tentar de novo"/vazio com convite para criar, cliente, status, total com "estimado", data, badge) em `lib/features/orders/presentation/orders_list_page.dart`
- [X] T048 [US2] Criar `orderDetailProvider` e `OrderDetailPage` (itens, quantidades, preços, total, observação; baixa itens se online; aviso "conecte-se uma vez" se não houver itens offline) em `lib/features/orders/presentation/order_detail_page.dart`
- [X] T049 [US2] Criar `SyncQueueDao.countPendingForUser` em `lib/features/sync/data/sync_queue_dao.dart` e o "Sair" na AppBar da lista avisando quantas pendências existem (FR-028) em `lib/features/orders/presentation/orders_list_page.dart`
- [X] T050 [US2] Criar `SyncTrigger` inicial (após login e na abertura com conexão: catálogo + página 1) em `lib/features/sync/presentation/sync_trigger.dart` e registrá-lo em `lib/app.dart`

**Checkpoint**: lista e detalhe funcionam offline; commit `feat: lista offline e catálogo`.

---

## Phase 5: User Story 3 — Criar, editar e mudar o status (P1)

**Goal**: formulário offline com validação, escrita + fila na mesma transação, transições por perfil.

**Independent Test**: em modo avião, criar, editar e enviar um pedido; tudo "pendente" e sobrevive a fechar o app.

### Testes da US3

- [X] T051 [P] [US3] Testar escrita do `OrdersRepository` em `test/features/orders/orders_repository_write_test.dart` (`R5: criar grava pedido, itens e fila na mesma transação`, `R5: falha ao enfileirar desfaz o pedido`, `R4: editar create não tentado reescreve o payload`, `R4: editar update já tentado cria nova entrada`, `R4: mudar status enfileira status e marca pending`, `R4: editar pedido fora de draft é recusado`, `R5: pedido sem itens baixados não pode ser editado`)
- [X] T052 [P] [US3] Testar `OrderFormNotifier` em `test/features/orders/order_form_notifier_test.dart` (`R4: sem cliente não salva`, `R4: sem itens ou com 101 itens não salva`, `R4: quantidade 0 ou 10000 não salva`, `R4: observação com 1001 caracteres não salva`, `R4: total estimado com preços locais`, `R4: produto inativo não pode ser adicionado`)
- [X] T053 [P] [US3] Testar `allowedTransitions` em `test/features/orders/order_status_test.dart` (`R4: vendedor dono só envia rascunho`, `R4: só admin fatura enviado`, `R4: faturado não tem transições`)

### Implementação da US3

- [X] T054 [US3] Criar `SyncOperation` e payloads de `contracts/sync-queue.md` (data-model.md `sync_queue.operation`, `sync_queue.payload`) em `lib/features/sync/domain/sync_operation.dart`
- [X] T055 [US3] Estender `SyncQueueDao` com `enqueue`, `lastEntryFor(orderId)` e `replacePayload` (regra de coalescência usando data-model.md `sync_queue.attempts`) em `lib/features/sync/data/sync_queue_dao.dart`
- [X] T056 [US3] Implementar `OrdersRepository.createDraft`, `updateDraft` e `changeStatus` em `db.transaction`, com id local uuid v4, nome e preço do produto gravados nos itens e regras de produtor de `contracts/sync-queue.md`, em `lib/features/orders/data/orders_repository.dart`
- [X] T057 [US3] Implementar `allowedTransitions(status, user, sellerUuid)` (FR-014) em `lib/features/orders/domain/order_status.dart`
- [X] T058 [US3] Criar `OrderFormNotifier` (família por id local ou novo; cliente, itens, observação, erros por campo validando data-model.md `order_items.quantity`, `orders.notes`, limites de 1 a 100 itens; total estimado; `save`) em `lib/features/orders/presentation/order_form_notifier.dart`
- [X] T059 [P] [US3] Criar `CustomerPicker` (busca local, carregando/erro/vazio) em `lib/features/customers/presentation/customer_picker.dart`
- [X] T060 [P] [US3] Criar `ProductPicker` (só ativos, busca local, carregando/erro/vazio) em `lib/features/products/presentation/product_picker.dart`
- [X] T061 [US3] Criar `OrderFormPage` (rotas `/pedidos/novo` e `/pedidos/:id/editar`, carregando/erro ao abrir pedido existente, erros por campo, total "estimado") em `lib/features/orders/presentation/order_form_page.dart`
- [X] T062 [US3] Adicionar ao detalhe "Editar" (só `draft` com data-model.md `orders.items_loaded` verdadeiro; senão explica que precisa de conexão uma vez) e os botões de transição de `allowedTransitions` em `lib/features/orders/presentation/order_detail_page.dart`

**Checkpoint**: US1–US3 completas offline (MVP P1); commit `feat: criar, editar e mudar status offline`.

---

## Phase 6: User Story 4 — Sincronização automática (P2)

**Goal**: fila enviada sozinha, em ordem, com backoff; 401 para tudo sem perder nada; recusas retêm só o pedido afetado. Inclui o schema v2.

**Independent Test**: criar/editar em modo avião, desligar o modo avião sem tocar no app; tudo vira "sincronizado" e existe no servidor.

### Testes da US4

- [X] T063 [P] [US4] Testar migração em `test/core/database/migration_test.dart` com `SchemaVerifier` (`R10: v1→v2 preserva pedidos, itens e fila`, `R10: colunas novas começam nulas`, `R10: schema v2 migrado é igual ao criado do zero`)
- [X] T064 [P] [US4] Testar backoff em `test/features/sync/backoff_test.dart` (`R6: intervalo cresce e para em 300 s`, `R6: 429 usa Retry-After`)
- [X] T065 [P] [US4] Testar `SyncProcessor` em `test/features/sync/sync_processor_test.dart` (`R6: create grava server_uuid, versão e itens do servidor`, `R6: entradas do mesmo pedido saem em ordem`, `R6: create seguido de status usa a versão atualizada`, `R6: falha de rede mantém a entrada e agenda nova tentativa`, `R2: 401 limpa só o token e preserva fila e pedidos`, `R6: 422 grava sync_error sem travar outros pedidos`, `R6: 404 marca pedido excluído no servidor`, `R6: ignora entradas de outro usuário`, `R6: duas chamadas simultâneas rodam uma vez`)
- [X] T066 [P] [US4] Testar descarte e correção em `test/features/orders/orders_repository_sync_error_test.dart` (`R6: corrigir pedido recusado reescreve a entrada bloqueada`, `R6: descartar restaura a versão do servidor`, `R6: descartar pedido nunca criado apaga o pedido local`)

### Implementação da US4

- [X] T067 [US4] Subir o schema para v2: adicionar data-model.md `orders.server_snapshot`, `orders.sync_error` e `sync_queue.next_attempt_at`, `schemaVersion` 2 e `onUpgrade` com `stepByStep` em `lib/core/database/app_database.dart` e tabelas; rodar `build_runner` e `make-migrations` (gera `drift_schemas/app_database/drift_schema_v2.json` e `test/generated_migrations/`)
- [X] T068 [P] [US4] Criar `Backoff` (`min(2^attempts × 2 s, 300 s)` + jitter de até 20%, relógio e random injetáveis) em `lib/features/sync/domain/backoff.dart`
- [X] T069 [US4] Adicionar `create`, `update` e `changeStatus` em `lib/features/orders/data/orders_api.dart` (`version` de data-model.md `orders.server_version`)
- [X] T070 [US4] Estender `SyncQueueDao` (`nextReadyHeads(userUuid, now)`, `markAttempt`, `scheduleRetry` em data-model.md `sync_queue.next_attempt_at`, `delete`, `nextWakeUp`) e `OrdersDao` (`applyServerResult`, `setSyncError` em data-model.md `orders.sync_error`) em `lib/features/sync/data/sync_queue_dao.dart` e `lib/features/orders/data/orders_dao.dart`
- [X] T071 [US4] Criar `SyncProcessor` (single-flight, regras de consumidor de `contracts/sync-queue.md` e tabela de research.md §4 exceto 409, que entra na US5) e `syncProcessorProvider` em `lib/features/sync/domain/sync_processor.dart`
- [X] T072 [US4] Completar `SyncTrigger`: rodar ao ficar online, ao autenticar, ao voltar ao primeiro plano (`AppLifecycleListener`), quando `sync_queue` muda e no `Timer` do próximo `next_attempt_at` em `lib/features/sync/presentation/sync_trigger.dart`
- [X] T073 [US4] Implementar `OrdersRepository.discardLocalChanges` e correção de pedido recusado (coalescência sobre entrada bloqueada) em `lib/features/orders/data/orders_repository.dart`
- [X] T074 [US4] Mostrar `sync_error` no detalhe com "Corrigir" e "Descartar alteração" (com confirmação) e aviso no item da lista em `lib/features/orders/presentation/order_detail_page.dart` e `lib/features/orders/presentation/orders_list_page.dart`
- [X] T075 [US4] Adicionar "Tentar agora" (zera `next_attempt_at` e roda o processador) e contador de pendências na lista em `lib/features/orders/presentation/orders_list_page.dart`

**Checkpoint**: sync automático funcionando; commit `feat: fila de sincronização e schema v2`.

---

## Phase 7: User Story 5 — Resolver conflitos (P2)

**Goal**: 409 vira "em conflito" com comparação e as escolhas "manter a minha" / "usar a do servidor".

**Independent Test**: editar offline, alterar o mesmo pedido no servidor via curl, reconectar e testar as duas escolhas.

### Testes da US5

- [X] T076 [P] [US5] Acrescentar ao `test/features/sync/sync_processor_test.dart` (`R8: 409 busca o pedido, grava snapshot e marca conflito`, `R8: conflito retém só aquele pedido`, `R8: 409 com GET falhando mantém conflito sem snapshot`)
- [X] T077 [P] [US5] Testar resolução em `test/features/orders/orders_repository_conflict_test.dart` (`R8: usar a do servidor substitui pedido e apaga a fila`, `R8: manter a minha reescreve a fila com a versão do snapshot`, `R8: manter a minha com pedido local enviado gera update e status`, `R8: servidor fora de draft não permite manter a minha`)

### Implementação da US5

- [X] T078 [US5] Criar `OrderConflict` (`local`, `server`, `canKeepMine`) em `lib/features/orders/domain/order_conflict.dart`, tratar 409 no `SyncProcessor` (grava data-model.md `orders.server_snapshot`) em `lib/features/sync/domain/sync_processor.dart` e implementar `resolveUseServer`, `resolveKeepMine` e `refetchSnapshot` em `lib/features/orders/data/orders_repository.dart`
- [X] T079 [US5] Criar `ConflictPage` (comparação de cliente, itens, observação e status; carregando/erro com nova busca do snapshot; só "usar a do servidor" com explicação quando o servidor não está em `draft`) na rota `/pedidos/:id/conflito`, abrindo direto ao tocar um pedido em conflito na lista (SC-006), em `lib/features/orders/presentation/conflict_page.dart`, `lib/core/router/app_router.dart` e `lib/features/orders/presentation/orders_list_page.dart`

**Checkpoint**: todas as histórias funcionam; commit `feat: resolução de conflitos`.

---

## Phase 8: Fechamento

**Purpose**: README, revisão e validação manual

- [X] T080 [P] Escrever `README.md`: como rodar (link para quickstart.md e `env.json.dist`), arquitetura (camadas, providers, fluxo da fila), decisões e trade-offs (chave embutida no binário, coalescência, varredura por janela, migração v1→v2), interpretações de research.md §13 e declaração de uso de IA
- [X] T081 Revisar o código: nenhum `print`, TODO ou código morto (`grep -rnE "print\(|TODO" lib test`); nenhum segredo no histórico (`git log -p | grep -iE "api_key|access_token|cpf"`); `const` onde possível
- [X] T082 Rodar `dart format .`, `flutter analyze` (zero avisos) e `flutter test` (todos passando)
- [ ] T083 Executar os cenários 1–12 de quickstart.md (o 12 mede SC-005) em emulador, incluindo modo avião, e registrar o resultado no README — 1–11 ✅ no Simulador iOS; 12 pendente (exige build `--profile` em aparelho ou emulador Android)
- [X] T084 Marcar o checklist de entrega e os requisitos R1–R12 em `REQUISITOS.md`

---

## Dependencies & Execution Order

### Fases

- **Setup (1)** → **Fundação (2)** → histórias.
- **US1 (3)**: depende só da Fundação.
- **US2 (4)**: depende de US1 (lista exige sessão para buscar páginas).
- **US3 (5)**: depende de US2 (catálogo, domínio e DAO de pedidos).
- **US4 (6)**: depende de US3 (fila preenchida). Traz o schema v2.
- **US5 (7)**: depende de US4 (processador e `server_snapshot`).
- **Fechamento (8)**: depois de todas.

As histórias são sequenciais por desenho: cada uma usa o que a anterior criou, e a migração v1→v2
só é "real" porque o v1 é entregue antes da US4.

### Dentro de cada história

Testes (falhando) → domínio → data (API, DAO, repositório) → Notifier → telas → commit.

### Oportunidades de paralelismo

- Setup: T002, T003, T004.
- Fundação: T006, T007, T009–T011, T016–T018, T022–T024.
- US1: T028, T029, T030.
- US2: T035–T040, T046.
- US3: T051–T053, T059, T060.
- US4: T063–T066, T068.
- US5: T076, T077.

## Parallel Example: User Story 2

```text
Testes juntos:  T035 catalog_repository_test · T036 orders_repository_read_test · T037 orders_list_notifier_test
Domínio junto:  T038 customers · T039 products · T040 orders/domain · T046 sync_badge
```

## Implementation Strategy

### MVP (P1)

1. Setup + Fundação.
2. US1 → validar login, reabrir offline e expiração.
3. US2 → validar lista offline e paginação.
4. US3 → validar criar/editar/enviar em modo avião. **MVP P1 completo** (pendências ficam guardadas).

### Incremental (P2)

5. US4 → sync automático + schema v2 (atende R6 e R10).
6. US5 → conflitos (R8).
7. Fechamento (R12).

## Notes

- Uma fase por vez; ao fim de cada uma: `dart format .`, `flutter analyze`, `flutter test`, commit.
- Se o comportamento mudar, atualizar spec/plano antes do código.
- Nunca editar `*.g.dart`; regenerar com `build_runner`.
- Testes exigidos pela constituição: Notifier (T037, T052), Repository (T036, T051, T066, T077), processador (T065, T076), migração (T063).
