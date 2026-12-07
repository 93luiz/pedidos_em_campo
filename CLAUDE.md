# Pedidos em Campo — contexto para o Claude Code

App Flutter do desafio prático do Grupo Btz (Desenvolvedor Mobile Pleno).
Offline-first: o vendedor consulta, cria e edita pedidos sem internet, e as
alterações sincronizam sozinhas quando a conexão volta.

## Onde está a verdade

- `REQUISITOS.md`: enunciado, resumo da API e requisitos R1–R12.
- `docs/api-swagger.json`: contrato real da API. **Consulte antes de assumir campos,
  paginação ou comportamento do 409.**
- `.specify/memory/constitution.md`: princípios do projeto (Spec Kit).
- `specs/<feature>/`: `spec.md`, `plan.md`, `tasks.md` gerados pelo Spec Kit.
- `docs/speckit-prompts.md`: prompts de cada etapa do fluxo.

## Fluxo (Spec Kit enxuto)

`constitution → specify → clarify → plan → tasks → analyze → implement (por fase)`

- Sem código de feature antes de spec, plano e tarefas aprovados.
- Se o comportamento mudar durante a implementação, **atualize a spec/plano antes do código**.
- Implemente uma fase de `tasks.md` por vez; ao fim de cada uma rode
  `dart format .`, `flutter analyze` e `flutter test`, e faça commit.
- Commits pequenos e claros (ex.: `feat: fila de sincronização`).
- Registre interpretações e decisões para o README conforme surgirem.

## Resumo técnico (detalhes no plan.md)

Riverpod (estado e DI), drift (SQLite, migrations com `schemaVersion`), dio,
flutter_secure_storage, connectivity_plus, go_router, uuid, mocktail.
Estrutura por feature com camadas `data`, `domain`, `presentation`.

## Regras que valem sempre

- **A UI lê só do SQLite.** A API só alimenta o banco e recebe a fila de sync.
- Escrita do pedido + item da fila na **mesma transação**.
- **401 limpa só o token** e leva ao login. Nunca apagar banco nem fila.
- **API key e token nunca são versionados**, nem aparecem em logs.
- Toda tela que carrega dados trata carregando, erro e vazio.
- Textos de interface em pt-BR; `const` sempre que possível; comentários só para o "porquê".
- Sem dependência nova sem justificativa.
- Nomes de teste carregam o ID do requisito (ex.: "R2: 401 preserva a fila").

## Comandos úteis

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs   # após mudar tabelas/DAOs
flutter run --dart-define-from-file=env.json
flutter analyze
flutter test
dart format .
```

## O que NÃO fazer

- Não commitar API key, senha, CPF ou token (`env.json` fica no `.gitignore`).
- Não ler a lista direto da API.
- Não trocar de gerenciador de estado ou de banco no meio do projeto.
- Não editar `*.g.dart` à mão; regenerar com o build_runner.
- Não deixar `print`, código morto ou TODOs soltos na entrega.
- Não afirmar que algo funciona sem ter rodado análise e testes.
