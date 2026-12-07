# Pedidos em Campo

App Flutter offline-first para vendedores em campo, desenvolvido como desafio
prático do processo seletivo do Grupo Btz (Desenvolvedor Mobile Pleno).

O vendedor consulta, cria, edita e muda o status de pedidos mesmo sem
internet. As alterações ficam numa fila local e são sincronizadas
automaticamente quando a conexão volta.

## Funcionalidades

- Login do usuário do app, com token e API key em armazenamento seguro
- Lista de pedidos com scroll infinito e estados de carregamento, erro e vazio
- Criar e editar pedido (cliente, itens e observação) e mudar o status
- Funcionamento offline com SQLite
- Fila de sincronização automática
- Indicador por pedido: sincronizado · pendente · conflito
- Resolução de conflito (409): manter a minha ou usar a do servidor
- Tratamento de sessão expirada (401) sem perder dados locais

## Como rodar

Pré-requisitos:
- Flutter `TODO` e Dart `TODO`
- Android Studio / Xcode, ou dispositivo conectado

### 1. Gerar a API key

1. Abra o Swagger: https://ws-teste-mobile.grupobtz.com.br/api/documentation
2. Chame `POST /api/v1/candidate/key` com o seu CPF e a senha recebida por e-mail.
3. A chave expira 5 dias após a emissão.

### 2. Configurar a API key

`TODO: descrever o método final. Proposta: informar a chave na tela de configuração do app (salva no secure storage), ou pré-preencher com --dart-define-from-file=env.json (arquivo no .gitignore).`

A chave **não** está versionada no repositório.

### 3. Preparar os dados na API

Seguindo a ordem do enunciado: cadastrar 1 usuário admin e 1 vendedor
(`/candidate/users`), depois clientes e produtos (`/candidate/customers` e
`/candidate/products`). `TODO: informar usuários/credenciais de teste sem expor dados sensíveis.`

### 4. Executar

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
flutter run --dart-define-from-file=env.json
```

### Testes e análise

```bash
flutter analyze
flutter test
```

## Arquitetura

Organização por feature, com camadas `data`, `domain` e `presentation`.
A UI lê sempre do SQLite; a API alimenta o banco e recebe a fila de sincronização.

`TODO: inserir diagrama simples do fluxo UI → Notifier → Repository → SQLite / fila → API.`

## Decisões e trade-offs

- **Riverpod** (Notifier/AsyncNotifier, sem code generation): `TODO justificar`.
- **drift**: tabelas e queries tipadas, streams reativos (`watch`) para alimentar a lista via Riverpod e migrations testáveis. Trade-off: code generation com `build_runner` e setup inicial maior.
- **Fila de sincronização em tabela própria**: `TODO justificar (durabilidade, ordem, retry, transação com a escrita do pedido)`.
- **UUID gerado no cliente**: permite criar pedido offline. `TODO confirmar no Swagger`.
- **Estratégia de conflito**: `TODO descrever o que dispara o 409 e como cada opção é aplicada`.
- **401**: limpa apenas o token e volta ao login; banco e fila são preservados.
- **Migrations**: v1 `TODO`, v2 `TODO`.

## Interpretações do enunciado

`TODO: registrar cada ponto ambíguo e a interpretação adotada (paginação, status válidos, regra do 409, escopo de clientes/produtos, etc.).`

## Testes

`TODO: o que está coberto (Notifier, Repository, migration) e o que ficou de fora.`

## Limitações e próximos passos

- `TODO: o que ficou de fora por falta de tempo.`
- `TODO: o que melhoraria com mais tempo.`

## Uso de IA

`TODO: se o desafio permitir, declarar que o Claude Code foi usado como apoio (estrutura inicial, boilerplate, testes) e que todo o código foi revisado e compreendido.`
