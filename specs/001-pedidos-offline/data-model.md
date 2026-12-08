# Data Model — Pedidos em Campo (001-pedidos-offline)

Banco local SQLite via drift (`lib/core/database/app_database.dart`). Valores monetários em
centavos (`int`); datas em UTC. Decisões e motivos em [research.md](research.md).

## Versões do schema

| Versão | Conteúdo | Por quê |
|---|---|---|
| **1** | `customers`, `products`, `orders`, `order_items`, `sync_queue` | Base: lista offline, criação/edição e fila (US1–US4). |
| **2** | `orders.server_snapshot`, `orders.sync_error`, `sync_queue.next_attempt_at` | Evolução para conflito (US5), recusa por dado inválido e backoff persistido. |

Migração 1→2: `stepByStep` com três `addColumn` (todas anuláveis, sem perda de dados). Testada
com `SchemaVerifier` a partir de dados reais da v1.

## Tabelas

### `customers` (v1) — somente leitura, espelho de `GET /candidate/customers`

| Coluna | Tipo | Regra |
|---|---|---|
| `uuid` | TEXT PK | uuid do servidor |
| `name` | TEXT | razão social |
| `document` | TEXT | CNPJ |
| `city` | TEXT | |
| `state` | TEXT | UF |
| `phone` | TEXT? | |

### `products` (v1) — somente leitura, espelho de `GET /candidate/products`

| Coluna | Tipo | Regra |
|---|---|---|
| `uuid` | TEXT PK | |
| `sku` | TEXT | |
| `name` | TEXT | |
| `unit` | TEXT | `UN`, `BOX`, `KG` |
| `price_cents` | INTEGER | de `"18.90"` → 1890 |
| `active` | BOOL | só `true` é selecionável (FR-015) |

### `orders` (v1, +2 colunas na v2)

| Coluna | Tipo | Regra |
|---|---|---|
| `id` | TEXT PK | uuid v4 local, imutável |
| `server_uuid` | TEXT? | nulo até a criação ser aceita |
| `user_uuid` | TEXT | conta local dona da linha (vendedor que criou ou usuário que baixou) |
| `customer_uuid` | TEXT | |
| `customer_name` | TEXT | desnormalizado (cliente pode sumir do catálogo) |
| `customer_document` | TEXT | |
| `seller_uuid` | TEXT? | do servidor; nulo antes de criar |
| `seller_name` | TEXT? | |
| `status` | TEXT | `draft` \| `sent` \| `invoiced` |
| `notes` | TEXT? | ≤ 1.000 caracteres |
| `total_cents` | INTEGER | estimado se `sync_status != synced` (FR-017) |
| `server_version` | INTEGER? | última versão conhecida do servidor; usada no lock otimista |
| `sync_status` | TEXT | `synced` \| `pending` \| `conflict` |
| `items_loaded` | BOOL | itens baixados/criados no aparelho |
| `created_at` | DATETIME | ordenação da lista (desc) |
| `updated_at` | DATETIME | |
| `server_snapshot` | TEXT? (**v2**) | JSON do `OrderResource` buscado após 409 |
| `sync_error` | TEXT? (**v2**) | JSON `{kind, operation, message, errors}` da recusa (422/403/404) exibido ao vendedor |

Índices: `UNIQUE(user_uuid, server_uuid)`; `(user_uuid, created_at DESC)`.

### `order_items` (v1)

| Coluna | Tipo | Regra |
|---|---|---|
| `id` | INTEGER PK autoinc | |
| `order_id` | TEXT FK → `orders.id` (cascade) | |
| `position` | INTEGER | ordem de exibição |
| `product_uuid` | TEXT | |
| `product_name` | TEXT | gravado na criação/edição |
| `quantity` | INTEGER | 1 a 9.999 |
| `unit_price_cents` | INTEGER | |
| `total_cents` | INTEGER | `quantity × unit_price_cents` (local) ou valor do servidor |

### `sync_queue` (v1, +1 coluna na v2)

| Coluna | Tipo | Regra |
|---|---|---|
| `id` | INTEGER PK autoinc | define a ordem de envio (FR-019) |
| `order_id` | TEXT FK → `orders.id` | id **local** do pedido |
| `user_uuid` | TEXT | só é enviada com a sessão deste usuário (FR-022) |
| `operation` | TEXT | `create` \| `update` \| `status` |
| `payload` | TEXT | JSON, ver [contracts/sync-queue.md](contracts/sync-queue.md) |
| `attempts` | INTEGER default 0 | incrementado antes de cada envio |
| `last_error` | TEXT? | último erro técnico (sem headers/segredos) |
| `created_at` | DATETIME | |
| `next_attempt_at` | DATETIME? (**v2**) | backoff; nulo = pode enviar já |

## Fora do banco (secure storage)

| Chave | Conteúdo |
|---|---|
| `api_key` | copiada de `API_KEY` (dart-define) no primeiro boot |
| `session` | JSON `{access_token, expires_at, user{uuid,name,email,type}}` |

O 401 e o logout apagam só `session`.

## Entidades de domínio (Dart, imutáveis)

- `Order` (`id`, `serverUuid?`, `customer`, `status`, `notes?`, `totalCents`, `isTotalEstimated`,
  `syncStatus`, `syncError?`, `items`, datas) — `isTotalEstimated = syncStatus != synced`.
- `OrderItem`, `Customer`, `Product`, `AppUser` (`uuid`, `name`, `email`, `type: admin|seller`),
  `Session` (`token`, `expiresAt`, `user`).
- `OrderConflict` (`local: Order`, `server: Order`, `canKeepMine = server.status == draft`).

## Regras de validação (formulário e repositório)

- Cliente obrigatório; 1 a 100 itens; quantidade 1 a 9.999; observação ≤ 1.000 caracteres.
- Só produtos `active = true` entram em itens novos.
- Editar cliente/itens/observação só com `status = draft` local.

## Estados

### Status do pedido (servidor)

```text
draft ──(dono ou admin)──▶ sent ──(só admin)──▶ invoiced
```

A UI mostra apenas a transição permitida ao perfil (FR-014).

### Situação de sincronização (local)

```text
            escrita local
 synced ─────────────────────▶ pending ──(todas as entradas aceitas)──▶ synced
                                 │  ▲
                        409      │  │ "manter a minha"
                                 ▼  │
                              conflict ──("usar a do servidor")──▶ synced

 pending + sync_error (422/403/404): retido; "corrigir" (reescreve a entrada) ou "descartar"
```

## Transações (princípio II)

Cada operação abaixo roda em um único `db.transaction`:

| Operação | Escritas |
|---|---|
| Criar pedido | `orders` + `order_items` + `sync_queue(create)` |
| Editar pedido | `orders` + troca de `order_items` + insere ou coalesce `sync_queue(update\|create)` |
| Mudar status | `orders.status` + `sync_queue(status)` |
| Envio aceito | dados do servidor em `orders`/`order_items` + `DELETE` da entrada |
| 409 | `server_snapshot` + `sync_status = conflict` |
| Usar a do servidor | `orders`/`order_items` ← snapshot + `DELETE` das entradas do pedido |
| Manter a minha | `server_version` ← snapshot + entradas reescritas + `sync_status = pending` |
| Sync de página | upsert dos pedidos `synced` + remoção dos ausentes na janela da página |
