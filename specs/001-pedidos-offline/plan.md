# Implementation Plan: Pedidos em Campo — pedidos offline com sincronização

**Branch**: `001-pedidos-offline` | **Date**: 2026-12-08 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/001-pedidos-offline/spec.md`

## Summary

App Flutter offline-first: a UI lê só do SQLite (drift); a API (`docs/api-swagger.json`) apenas
alimenta o banco e recebe uma fila de sincronização. Pedidos criados offline têm id local e
recebem o `server_uuid` quando a criação é aceita. Um `SyncProcessor` envia a fila em ordem por
pedido, com backoff; 409 busca a versão do servidor e abre a escolha "manter a minha" / "usar a do
servidor"; 401 apaga só o token. Riverpod (sem codegen) para estado e DI; schema v1 → v2 com
migração testada. Detalhes em [research.md](research.md) e [data-model.md](data-model.md).

## Technical Context

**Language/Version**: Dart 3.14, Flutter 3.50.1

**Primary Dependencies**: flutter_riverpod 3.x, drift + drift_flutter (dev: drift_dev,
build_runner), dio, flutter_secure_storage, connectivity_plus, go_router, uuid (versões estáveis
atuais via `flutter pub add`)

**Storage**: SQLite (drift), `schemaVersion` 2; segredos no flutter_secure_storage

**Testing**: flutter_test, mocktail, drift `NativeDatabase.memory()`, `SchemaVerifier` (drift_dev)

**Target Platform**: Android e iOS (celular)

**Project Type**: mobile-app (consome API REST existente)

**Performance Goals**: lista abre em ≤ 1 s com dados locais; rolagem fluida com 100+ pedidos;
primeira pendência enviada ≤ 30 s após a conexão voltar (SC-003, SC-005)

**Constraints**: offline-capable; token de 6 h sem refresh; 60 criações/min; `per_page` ≤ 100;
API key só no build; esforço alvo 6–8 h

**Scale/Scope**: 1 usuário por vez no aparelho; centenas de pedidos; ~6 telas (login, lista,
detalhe, formulário, seletor de cliente/produto, conflito)

## Constitution Check

*GATE: avaliado antes da Fase 0 e revisto após a Fase 1.*

| Princípio | Como o plano cumpre | Status |
|---|---|---|
| I. Offline-first | Telas observam streams do drift; API só em `data/*_api.dart`, chamada por repositórios e pelo processador. | ✅ |
| II. Nunca perder dados | Escrita + fila em `db.transaction`; 401/logout apagam só `session`; 409 vira conflito com escolha explícita; migração sem `destructiveFallback`. | ✅ |
| III. Segredos protegidos | `env.json` no `.gitignore`; key e token no secure storage; sem `LogInterceptor`; `last_error` sem headers. Trade-off da key no binário vai ao README. | ✅ |
| IV. Feature + Riverpod | `features/{auth,orders,sync,customers,products}/{data,domain,presentation}`; lógica em Notifiers/repositórios. | ✅ |
| V. Testes direcionados | Notifier de pedidos, `OrdersRepository`, `SyncProcessor`, migração v1→v2; nomes com ID do requisito. | ✅ |
| VI. Simplicidade | Só as dependências pedidas; sem `intl` nem riverpod_generator; dúvidas registradas em research §13. | ✅ |
| VII. Qualidade | Lista, detalhe e seletores com carregando/erro/vazio; `flutter analyze` limpo; textos pt-BR. | ✅ |

**Pós-design**: sem violações; tabela de complexidade vazia.

## Project Structure

### Documentation (this feature)

```text
specs/001-pedidos-offline/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   ├── api.md            # endpoints consumidos, headers, mapeamento de erros
│   └── sync-queue.md     # payloads e regras produtor/consumidor da fila
└── tasks.md              # /speckit-tasks
```

### Source Code (repository root)

```text
lib/
├── main.dart                         # ProviderScope + bootstrap (config, key no secure storage)
├── app.dart                          # MaterialApp.router, tema, gatilhos de sync (lifecycle)
├── core/
│   ├── config/app_config.dart        # API_BASE_URL, API_KEY (String.fromEnvironment)
│   ├── network/                      # dio_provider, interceptors, api_failure.dart, envelope
│   ├── database/                     # app_database.dart, tables/, migrations (stepByStep); DAOs ficam nas features
│   ├── storage/secure_store.dart     # api_key e session
│   ├── connectivity/                 # stream "ficou online"
│   ├── router/app_router.dart        # go_router + redirect por sessão
│   ├── theme/app_theme.dart
│   └── utils/money.dart              # centavos ↔ "18.90", formatação R$ e datas pt-BR
└── features/
    ├── auth/
    │   ├── data/                     # auth_api.dart, auth_repository.dart
    │   ├── domain/                   # app_user.dart, session.dart
    │   └── presentation/             # session_notifier.dart, login_page.dart
    ├── customers/
    │   ├── data/                     # customers_api.dart, customers_repository.dart
    │   ├── domain/customer.dart
    │   └── presentation/             # customer_picker.dart
    ├── products/                     # mesma forma de customers (product_picker.dart)
    ├── orders/
    │   ├── data/                     # orders_api.dart, orders_dao.dart, orders_repository.dart, mappers.dart
    │   ├── domain/                   # order.dart, order_item.dart, order_status.dart, sync_status.dart, order_conflict.dart
    │   └── presentation/             # orders_list_notifier, orders_list_page, order_detail_page,
    │                                 # order_form_notifier, order_form_page, conflict_page, widgets/sync_badge.dart
    └── sync/
        ├── data/sync_queue_dao.dart
        ├── domain/                   # sync_processor.dart, backoff.dart, sync_operation.dart
        └── presentation/             # sync_trigger.dart (providers que disparam o processador)

test/
├── core/database/migration_test.dart          # v1 → v2 com dados (SchemaVerifier)
├── core/{utils,network,router}/…_test.dart     # helpers, interceptors, redirect
├── features/auth/                             # auth_repository, session_notifier
├── features/customers/catalog_repository_test.dart
├── features/orders/orders_repository_{read,write,sync_error,conflict}_test.dart
├── features/orders/order_status_test.dart
├── features/sync/backoff_test.dart
├── features/orders/orders_list_notifier_test.dart
├── features/orders/order_form_notifier_test.dart
├── features/sync/sync_processor_test.dart
└── helpers/                                   # banco em memória, fakes, fixtures JSON

drift_schemas/app_database/                    # drift_schema_v1.json, drift_schema_v2.json
test/generated_migrations/                     # gerado por drift_dev make-migrations
```

**Structure Decision**: app Flutter único, organizado por feature com `data/domain/presentation`
e um `core` transversal, como exigido pelo princípio IV.

## Design em uma página

**Providers principais** (todos manuais):

| Provider | Tipo | Papel |
|---|---|---|
| `appDatabaseProvider` | `Provider<AppDatabase>` | sobrescrito com banco em memória nos testes |
| `dioProvider` | `Provider<Dio>` | interceptors de key, Bearer e 401 |
| `sessionProvider` | `NotifierProvider<SessionNotifier, SessionState>` | `unknown`/`authenticated(user)`/`unauthenticated(reason)`; `login`, `logout`, `expire` |
| `ordersRepositoryProvider` | `Provider<OrdersRepository>` | escrita transacional, refresh de páginas, detalhe, conflito |
| `ordersListProvider` | `NotifierProvider<OrdersListNotifier, OrdersListState>` | itens do stream + limite, `loadMore`, `refresh`, erro de página |
| `orderFormProvider` | `NotifierProvider.family` | rascunho do formulário, validação, total estimado, salvar |
| `orderDetailProvider` | `StreamProvider.family` | pedido + itens do banco; dispara download dos itens se online |
| `syncProcessorProvider` | `Provider<SyncProcessor>` | single-flight, backoff, timer |
| `syncTriggerProvider` | `Provider` | escuta conectividade, sessão e lifecycle e chama `processor.run()` |

**Fluxos-chave**

1. **Boot**: lê config → copia key para o secure storage se ausente → lê sessão → `go_router`
   decide `/login` ou `/pedidos` → se autenticado e online: sync de catálogo, página 1 e fila.
2. **401 em qualquer chamada**: interceptor → `SessionNotifier.expire()` (apaga só `session`) →
   redirect `/login?motivo=sessao-expirada`. Fila e pedidos intocados; novo login dispara a fila.
3. **Salvar pedido**: `OrderFormNotifier.save()` valida → `OrdersRepository.saveDraft()` em
   transação (pedido + itens + fila, com coalescência) → `SyncTrigger.kick()`.
4. **Sync**: regras em [contracts/sync-queue.md](contracts/sync-queue.md).
5. **Conflito**: tela compara `Order` local × snapshot; ações chamam
   `OrdersRepository.resolveKeepMine/resolveUseServer` e disparam a fila.

**Rotas**: `/` (carregando a sessão), `/login`, `/pedidos`, `/pedidos/novo`, `/pedidos/:id`, `/pedidos/:id/editar`,
`/pedidos/:id/conflito` (`:id` = id local).

## Estratégia de testes (R11, R10, princípio V)

| Alvo | Como | Casos mínimos |
|---|---|---|
| `OrdersRepository` | drift em memória + `OrdersApi` mockado (mocktail) | R4/R5: criar grava pedido + fila juntos (rollback se falhar); edição coalesce o `create` não enviado; R5: refresh não sobrescreve `pending`; R8: "usar a do servidor" descarta fila; "manter a minha" reescreve com versão do snapshot |
| `OrdersListNotifier` | `ProviderContainer` com repositório mockado | R3: `loadMore` usa banco antes da API; para em `last_page`; erro de página mantém itens e permite tentar de novo; vazio |
| `OrderFormNotifier` | idem | R4: validações (sem cliente, 0/101 itens, quantidade, 1.001 caracteres); total estimado |
| `SyncProcessor` | drift em memória + API mockada + relógio injetável | R6: ordem por pedido; backoff e `next_attempt_at`; R2: 401 limpa token e preserva fila; R8: 409 marca conflito e retém só aquele pedido; 422 grava `sync_error` sem travar outros; FR-022: ignora fila de outro usuário |
| Migração | `SchemaVerifier`, dados reais v1 | R10: v1→v2 preserva pedidos, itens e fila; colunas novas nulas; schema v2 válido |

## Ordem de implementação sugerida (vira fases no tasks.md)

1. Setup: dependências, `env.json`, lints, `core` (config, dio, secure store, tema, router).
2. Banco **v1** (tabelas) + teste de criação; commit. DAOs entram nas histórias.
3. Auth (US1): login, sessão, 401 → login.
4. Catálogo + lista offline (US2): clientes, produtos, páginas, detalhe.
5. Criação/edição/status (US3) com fila e coalescência.
6. `SyncProcessor` (US4) com retry; nesta fase sobe o schema para **v2** (`next_attempt_at`,
   `sync_error`, `server_snapshot`) + teste de migração.
7. Conflitos (US5).
8. Polimento: estados vazios/erro, logout com aviso, README (decisões, trade-off da key,
   interpretações de research §13).

## Complexity Tracking

Sem violações da constituição.
