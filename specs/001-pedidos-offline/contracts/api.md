# Contrato consumido — API testeMobile v1

Subconjunto de `docs/api-swagger.json` usado pelo app. Base: `API_BASE_URL` + `/api/v1`.
Envelope de sucesso: `{status, message, data, meta?}`. Erro: `ApiError {status, message, errors?}`.

## Headers (interceptors do dio)

| Interceptor | Header | Quando |
|---|---|---|
| `ApiKeyInterceptor` | `X-Api-Key: <api_key do secure storage>` | todas as requisições |
| `AuthInterceptor` | `Authorization: Bearer <access_token>` | quando há sessão |
| `UnauthorizedInterceptor` | — | 401 fora de `/auth/login` → `SessionNotifier.expire()` |

Nenhum interceptor registra headers ou corpos.

## Endpoints

| Uso | Método e caminho | Corpo / query | Resposta usada |
|---|---|---|---|
| Login | `POST /auth/login` | `{email, password}` | `data: {access_token, expires_at, user{uuid,name,email,type}}` |
| Logout | `POST /auth/logout` | — | melhor esforço; falha é ignorada |
| Clientes | `GET /candidate/customers` | `page`, `per_page=100` | `data[]: CustomerResource`, `meta.last_page` |
| Produtos | `GET /candidate/products` | `page`, `per_page=100` | `data[]: ProductResource` (inclui inativos) |
| Lista de pedidos | `GET /orders` | `page`, `per_page=20` | `data[]: OrderSummaryResource` (sem itens), `meta` |
| Detalhe | `GET /orders/{uuid}` | — | `data: OrderResource` (com `items[]`) |
| Criar | `POST /orders` | `{customer_uuid, notes?, items[{product_uuid, quantity}]}` | `201 data: OrderResource` |
| Editar | `PUT /orders/{uuid}` | `{customer_uuid, notes?, items[], version}` | `data: OrderResource` |
| Status | `PATCH /orders/{uuid}/status` | `{status: sent\|invoiced, version}` | `data: OrderResource` |

Não usados (fora de escopo): `DELETE /orders/{uuid}`, CRUD de clientes, produtos e usuários,
`/candidate/key` (só na preparação do ambiente, ver [quickstart](../quickstart.md)).

## Mapeamento de erros (`ApiFailure`, sealed)

| HTTP / situação | `ApiFailure` | Comportamento |
|---|---|---|
| sem resposta, timeout | `NetworkFailure` | transitório → backoff |
| 5xx | `ServerFailure` | transitório → backoff |
| 429 | `RateLimitedFailure(retryAfter)` | login: "Tente novamente em N s"; fila: espera `Retry-After` |
| 401 em `/auth/login` | `InvalidCredentialsFailure(message)` | mensagem do servidor (E27 ou E16) |
| 401 nas demais | `UnauthorizedFailure` | limpa só o token → login com motivo |
| 403 (E36) | `ForbiddenFailure(message)` | fila: `sync_error` |
| 404 (E33) | `NotFoundFailure` | fila: `sync_error` "excluído no servidor"; detalhe: remove se `synced` |
| 409 (E34/E35) | `ConflictFailure(message)` | busca `GET /orders/{uuid}` → conflito |
| 422 (E12) | `ValidationFailure(message, errors)` | fila: `sync_error` com erros por campo |

## Conversões

- `total`, `unit_price`, `price`: texto `"18.90"` → centavos `int`.
- `created_at`/`updated_at`: ISO 8601 com offset → `DateTime` UTC.
- `status`: `draft/sent/invoiced` ↔ enum `OrderStatus`; rótulos pt-BR: Rascunho, Enviado,
  Faturado.
