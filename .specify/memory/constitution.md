# Constituição — Pedidos em Campo

## Princípios Fundamentais

### I. Offline-first

- A interface DEVE ler dados **somente** do banco local (SQLite via drift). Nenhuma tela
  lê pedidos, clientes ou produtos diretamente da API.
- A API DEVE servir apenas para alimentar o banco local e receber a fila de sincronização.
- Criar e editar pedidos DEVE funcionar sem conexão; a sincronização acontece sozinha quando
  a conexão volta.

**Justificativa**: o vendedor trabalha em regiões com internet instável (R3, R5, R6). Uma
única fonte de leitura elimina estados divergentes entre tela e servidor.

### II. Nunca perder dados do usuário (INEGOCIÁVEL)

- Erro 401 ou logout DEVE limpar apenas o token e levar ao login. É PROIBIDO apagar o banco
  local ou a fila de pendências nesses casos.
- Toda escrita do usuário e o item correspondente da fila de sincronização DEVEM ser gravados
  na **mesma transação**: ou os dois persistem, ou nenhum.
- Conflitos (409) NUNCA são resolvidos descartando dados em silêncio; o usuário escolhe entre
  "manter a minha" e "usar a do servidor".

**Justificativa**: perder um pedido coletado em campo é a pior falha possível do app
(R2, R6, R8).

### III. Segredos protegidos

- Em execução, API key e token DEVEM ficar apenas em armazenamento seguro
  (flutter_secure_storage). A API key tem origem no build (`--dart-define-from-file=env.json`),
  nunca é exibida nem editável no app, e o trade-off de ir embutida no binário DEVE constar no
  README.
- API key, token, senha e CPF NUNCA são versionados (`env.json` fica no `.gitignore`) e
  NUNCA aparecem em logs, incluindo headers de requisições registrados pelo cliente HTTP.

**Justificativa**: a chave identifica o candidato e o token identifica o usuário; vazamento
compromete ambos (R1).

### IV. Arquitetura por feature com Riverpod

- Riverpod DEVE ser usado para estado e injeção de dependência (R9).
- O código DEVE ser organizado por feature, com as camadas `data`, `domain` e `presentation`.
- Widgets NÃO contêm lógica de negócio; ela vive em Notifiers, casos de uso e repositórios.

**Justificativa**: separação clara torna a lógica testável sem widgets e facilita a
avaliação da arquitetura.

### V. Testes direcionados

- DEVE existir ao menos um Notifier e um Repository com testes unitários (R11).
- Migrations do banco DEVEM ser testadas com dados reais de uma versão anterior (R10).
- Nomes de teste DEVEM carregar o ID do requisito (ex.: "R2: 401 preserva a fila").

**Justificativa**: testes focados nas regras críticas (fila, 401, migrations) dão mais
confiança por hora investida do que cobertura ampla.

### VI. Simplicidade e escopo

- Os requisitos obrigatórios (R1–R12) têm prioridade sobre qualquer extra; o esforço alvo é
  de 6 a 8 horas.
- Nenhuma dependência nova entra sem justificativa registrada.
- Dúvidas e interpretações do enunciado DEVEM ser registradas no README, junto com decisões
  e trade-offs (R12).

**Justificativa**: o prazo é curto e a avaliação considera como as decisões são tomadas e
justificadas.

### VII. Qualidade de entrega

- Toda tela que carrega dados DEVE tratar os estados de carregando, erro e vazio.
- `flutter analyze` DEVE terminar sem avisos.
- Textos de interface DEVEM estar em português do Brasil.

**Justificativa**: estados explícitos evitam telas quebradas em conexão instável, e um
código limpo de avisos reflete o padrão esperado de um desenvolvedor pleno.

## Restrições Técnicas

- Stack: Flutter, Riverpod, drift (migrations via `schemaVersion`), dio,
  flutter_secure_storage, connectivity_plus, go_router, uuid e mocktail.
- `docs/api-swagger.json` é o contrato da API; campos, paginação e comportamento do 409 DEVEM
  ser conferidos nele antes de qualquer suposição.
- Não trocar gerenciador de estado nem banco no meio do projeto.
- Arquivos `*.g.dart` são gerados pelo build_runner e NUNCA editados à mão.

## Fluxo de Desenvolvimento e Portões de Qualidade

- Fluxo Spec Kit: `constitution → specify → clarify → plan → tasks → analyze → implement`.
  Nenhum código de feature antes de spec, plano e tarefas aprovados.
- Se o comportamento mudar durante a implementação, a spec e o plano DEVEM ser atualizados
  antes do código.
- A implementação avança uma fase de `tasks.md` por vez. Ao fim de cada fase: `dart format .`,
  `flutter analyze` e `flutter test` passando, seguidos de um commit pequeno e descritivo.
- Nada é declarado funcionando sem análise e testes executados.
- A entrega não contém `print`, código morto nem TODOs soltos.

## Governança

- Esta constituição prevalece sobre outras práticas do projeto; `CLAUDE.md` é o guia
  operacional do dia a dia e não pode contradizê-la.
- O "Constitution Check" de cada `plan.md` DEVE verificar os sete princípios; qualquer
  violação precisa ser justificada na tabela de complexidade do plano.
- Emendas são feitas por `/speckit-constitution`, com versionamento semântico: MAJOR para
  remoção ou redefinição de princípio, MINOR para princípio ou seção nova, PATCH para
  ajustes de redação.

**Versão**: 1.0.1 | **Ratificada em**: 2026-12-07 | **Última emenda**: 2026-12-08
