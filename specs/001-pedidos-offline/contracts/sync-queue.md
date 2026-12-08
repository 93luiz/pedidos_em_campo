# Contrato interno — fila de sincronização

Contrato entre `OrdersRepository` (produtor) e `SyncProcessor` (consumidor). Tabela em
[data-model.md](../data-model.md).

## Payloads (`sync_queue.payload`, JSON)

| `operation` | Payload | Requisição gerada |
|---|---|---|
| `create` | `{"customer_uuid": "…", "notes": "…"\|null, "items": [{"product_uuid": "…", "quantity": 2}]}` | `POST /orders` |
| `update` | mesmo formato de `create` | `PUT /orders/{server_uuid}` + `version` = `orders.server_version` |
| `status` | `{"status": "sent"\|"invoiced"}` | `PATCH /orders/{server_uuid}/status` + `version` |

`version` nunca é gravada no payload: é lida de `orders.server_version` no envio.

## Regras do produtor (`OrdersRepository`)

1. Escrita do pedido e entrada da fila na **mesma transação**.
2. **Coalescência**: se a última entrada do pedido tem a mesma operação (`create` ou `update`) e
   (`attempts = 0` ou o pedido tem `sync_error`), o payload é substituído; senão, nova entrada.
   Editar um pedido com `create` ainda não tentado reescreve o `create`.
3. Toda escrita marca `orders.sync_status = pending` e limpa `sync_error`.
4. Após a transação, notifica o processador (`SyncTrigger.kick()`).

## Regras do consumidor (`SyncProcessor`)

1. Single-flight; só roda com sessão válida; só lê entradas com `user_uuid` = usuário logado.
2. Por pedido, só a entrada de menor `id`; pedidos com `sync_status = conflict` ou `sync_error`
   são pulados; entradas com `next_attempt_at` no futuro esperam.
3. Antes de enviar: `attempts++` (marca "já tentada", impede coalescência).
4. Resultado por resposta: tabela da seção 4 de [research.md](../research.md).
5. Backoff: `min(2^attempts × 2 s, 300 s)` + jitter de até 20%; 429 usa `Retry-After`.
6. Ao terminar, agenda `Timer` para o menor `next_attempt_at` pendente.

## Invariantes (verificados em testes)

- Nenhuma entrada é apagada sem 2xx do servidor ou escolha explícita do vendedor.
- 401 não altera `sync_queue` nem `orders`.
- Entradas de um pedido nunca saem fora de ordem.
- Um pedido retido (conflito/recusa) não bloqueia os demais.
