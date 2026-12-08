# Quickstart — Pedidos em Campo

Como preparar o ambiente, rodar o app e validar as histórias da spec.

## Pré-requisitos

- Flutter 3.50.x / Dart 3.14 (`flutter --version`), Android Studio ou Xcode com um emulador.
- CPF e senha do candidato (recebidos por e-mail). **Nunca** commitar esses valores.

## 1. Preparar a API (uma vez)

Base: `https://ws-teste-mobile.grupobtz.com.br/api/v1`. Ordem: chave → usuários → clientes e
produtos. A chave vale 5 dias: gere só quando for começar.

```bash
BASE=https://ws-teste-mobile.grupobtz.com.br/api/v1

# Chave do candidato (guarde o campo data.key)
curl -s -X POST "$BASE/candidate/key" -H 'Content-Type: application/json' \
  -d '{"cpf":"<CPF>","password":"<SENHA_DO_EMAIL>"}'

KEY='<CHAVE>'

# 1 admin e 1 vendedor
curl -s -X POST "$BASE/candidate/users" -H "X-Api-Key: $KEY" -H 'Content-Type: application/json' \
  -d '{"name":"Admin","email":"admin@exemplo.com","password":"<SENHA>","type":"admin"}'
curl -s -X POST "$BASE/candidate/users" -H "X-Api-Key: $KEY" -H 'Content-Type: application/json' \
  -d '{"name":"Bia Vendedora","email":"bia@exemplo.com","password":"<SENHA>","type":"seller"}'

# Clientes e produtos (repita com outros dados)
curl -s -X POST "$BASE/candidate/customers" -H "X-Api-Key: $KEY" -H 'Content-Type: application/json' \
  -d '{"name":"Mercado Bom Preço Ltda","document":"11.222.333/0001-81","city":"São Paulo","state":"SP"}'
curl -s -X POST "$BASE/candidate/products" -H "X-Api-Key: $KEY" -H 'Content-Type: application/json' \
  -d '{"sku":"CAFE-500","name":"Café Torrado 500g","unit":"UN","price":18.90}'
```

## 2. Configurar o build

Copie `env.example.json` para `env.json` na raiz (já está no `.gitignore`) e preencha:

```json
{
  "API_BASE_URL": "https://ws-teste-mobile.grupobtz.com.br",
  "API_KEY": "<CHAVE>"
}
```

A chave entra só no build; o app nunca a exibe nem pede.

## 3. Rodar

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run --dart-define-from-file=env.json
```

## 4. Qualidade

```bash
dart format .
flutter analyze          # sem avisos
flutter test             # unitários + migração v1→v2
```

Após mudar tabelas: `dart run drift_dev make-migrations` (gera o dump do schema em
`drift_schemas/` e os helpers de teste).

## 5. Validação manual (emulador, incluindo modo avião)

| # | Cenário | Esperado | Spec |
|---|---|---|---|
| 1 | Entrar como vendedor | Lista de pedidos; reabrir o app entra direto, mesmo offline | US1 |
| 2 | Senha errada 11× seguidas | Mensagem pt-BR; depois "tente em N s" | US1-2, US1-6 |
| 3 | Modo avião → abrir lista e rolar até o fim | Pedidos salvos, sem erro bloqueante | US2-1 |
| 4 | Online → rolar até o fim | Carregador, nova página, para no fim sem erro | US2-2, US2-3 |
| 5 | Modo avião → criar pedido com 3 itens, editar, marcar como enviado | Aparece "pendente", total "estimado"; sobrevive a fechar o app | US3, SC-001, SC-007 |
| 6 | Desligar modo avião sem tocar no app | Em até 30 s vira "sincronizado"; existe no servidor | US4, SC-003 |
| 7 | Editar pedido offline; no servidor, `PUT` o mesmo pedido via curl com Bearer; reconectar | "em conflito"; comparar; testar as duas escolhas | US5 |
| 8 | Conflito com pedido já `sent` no servidor | Só "usar a do servidor", com explicação | US5-5 |
| 9 | Com pendências offline, adiantar o relógio do emulador em 7 h e reabrir o app | Volta ao login com motivo; pedidos e pendências intactos; após entrar, enviados | US1-4, US1-5, SC-002 |
| 10 | Desativar no servidor um produto usado em pedido pendente | Pedido mostra motivo; outros pedidos sincronizam | US4-6 |
| 11 | Entrar como admin | Vê todos os pedidos; pode faturar pedido enviado | FR-014 |
| 12 | Com 100+ pedidos salvos, abrir a lista em modo avião (build `--profile`) e rolar até o fim | Lista visível em ≤ 1 s; rolagem sem travamentos (DevTools sem frames janky) | SC-005 |

O cenário 9 exercita a expiração local; o 401 vindo do servidor no meio do envio é coberto pelos
testes do `SyncProcessor` ("R2: 401 preserva a fila").
