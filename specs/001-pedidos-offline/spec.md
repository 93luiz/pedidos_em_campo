# Feature Specification: Pedidos em Campo — pedidos offline com sincronização

**Feature Branch**: `001-pedidos-offline`

**Created**: 2026-12-07

**Status**: Draft

**Input**: User description: "Especificação do app Pedidos em Campo: vendedores visitam clientes
em regiões com internet instável e precisam consultar, criar e editar pedidos mesmo sem conexão,
com sincronização automática quando a internet volta (prompt da etapa 2 de
`docs/speckit-prompts.md`, R1–R8 de `REQUISITOS.md`)."

## Clarifications

### Session 2026-12-08

- Q: Exclusão de pedidos entra no escopo? → A: Não; o R4 pede só criar, editar e mudar status.
- Q: Como tratar o perfil administrador? → A: Entra no app, vê todos os pedidos e pode faturar
  pedidos enviados.
- Q: Sincronizar também em segundo plano? → A: Não; só com o app aberto.
- Q: Como lidar com criação duplicada quando a resposta se perde? → A: Risco aceito e
  documentado no README como limitação da API.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Entrar no app e manter a sessão (Priority: P1)

O vendedor entra com e-mail e senha do usuário do app. A sessão dura um período limitado
definido pelo servidor e não é renovada automaticamente. Quando ela expira (ou é recusada), o
app leva o vendedor de volta ao login **sem apagar** pedidos salvos nem pendências; após entrar
de novo, tudo continua de onde parou.

**Why this priority**: sem sessão válida nada sincroniza; perder trabalho de campo por uma
sessão expirada é a falha mais grave possível (R1, R2).

**Independent Test**: entrar, criar um pedido offline, forçar a expiração da sessão, entrar de
novo e verificar que o pedido e sua pendência continuam lá e são enviados.

**Acceptance Scenarios**:

1. **Given** credenciais válidas e conexão, **When** o vendedor entra, **Then** vê a lista de
   pedidos e a sessão fica guardada de forma protegida no aparelho.
2. **Given** credenciais inválidas, **When** o vendedor tenta entrar, **Then** vê uma mensagem
   clara em pt-BR e continua na tela de login.
3. **Given** uma sessão guardada e ainda válida, **When** o app é reaberto, **Then** o vendedor
   vai direto à lista, mesmo sem internet.
4. **Given** pedidos e pendências locais, **When** o servidor recusa a sessão (expirada ou
   inválida), **Then** o app volta ao login, informa o motivo e mantém todos os pedidos e
   pendências.
5. **Given** que o vendedor voltou ao login por sessão expirada, **When** entra de novo,
   **Then** as pendências retomam o envio automaticamente.
6. **Given** muitas tentativas de login seguidas, **When** o servidor limita novas tentativas,
   **Then** o app informa quanto tempo esperar.

---

### User Story 2 - Consultar pedidos, com ou sem internet (Priority: P1)

O vendedor vê seus pedidos (mais novos primeiro) em uma lista com rolagem infinita, mesmo sem
conexão. Cada pedido mostra cliente, status, total, data e a situação de sincronização:
**sincronizado**, **pendente** ou **em conflito**. Ao abrir um pedido, vê os itens.

**Why this priority**: consultar pedidos é o uso mais frequente em campo e precisa funcionar
offline (R3, R5, R7).

**Independent Test**: com pedidos já baixados, ativar o modo avião, abrir o app e rolar a
lista até o fim; verificar estados de carregamento, erro, vazio e o indicador de cada pedido.

**Acceptance Scenarios**:

1. **Given** pedidos salvos no aparelho, **When** o vendedor abre a lista offline, **Then** vê
   os pedidos salvos, sem mensagem de erro bloqueante.
2. **Given** conexão disponível, **When** o vendedor chega ao fim da lista, **Then** a próxima
   página é trazida do servidor, guardada no aparelho e exibida, com indicador de carregamento.
3. **Given** que não há mais páginas, **When** o vendedor chega ao fim, **Then** a lista para de
   carregar sem erro.
4. **Given** falha ao buscar uma página, **When** isso acontece, **Then** o vendedor vê uma
   mensagem de erro com opção de tentar de novo, e os pedidos já exibidos continuam visíveis.
5. **Given** nenhum pedido no aparelho nem no servidor, **When** a lista abre, **Then** aparece
   o estado vazio com convite para criar um pedido.
6. **Given** um pedido com alteração ainda não enviada, **When** aparece na lista, **Then**
   mostra o indicador "pendente"; após o envio, passa a "sincronizado".
7. **Given** conexão, **When** o vendedor puxa a lista para baixo, **Then** os dados são
   atualizados a partir do servidor sem descartar alterações locais pendentes.
8. **Given** um pedido cujos itens já foram baixados, **When** o vendedor o abre offline,
   **Then** vê cliente, itens, quantidades, preços, total e observação.

---

### User Story 3 - Criar, editar e mudar o status de pedidos (Priority: P1)

O vendedor cria um pedido escolhendo um cliente, adicionando itens (produto e quantidade) e,
se quiser, uma observação. Pode editar pedidos em rascunho e enviá-los (rascunho → enviado).
Tudo funciona offline: a alteração é salva no aparelho e entra na fila de envio. Clientes e
produtos são apenas selecionados, nunca cadastrados no app.

**Why this priority**: é o trabalho que gera valor em campo (R4, R5).

**Independent Test**: em modo avião, criar um pedido, editá-lo e enviá-lo; verificar que tudo
aparece na lista como "pendente" e sobrevive ao fechamento do app.

**Acceptance Scenarios**:

1. **Given** clientes e produtos disponíveis no aparelho, **When** o vendedor cria um pedido
   com cliente e ao menos um item (com ou sem internet), **Then** o pedido aparece na lista
   como rascunho "pendente".
2. **Given** um formulário sem cliente ou sem itens, quantidade fora de 1 a 9.999, mais de
   100 itens ou observação com mais de 1.000 caracteres, **When** o vendedor tenta salvar,
   **Then** vê qual campo corrigir e nada é salvo.
3. **Given** um pedido em rascunho, **When** o vendedor altera cliente, itens ou observação e
   salva, **Then** a alteração aparece imediatamente e fica "pendente".
4. **Given** um pedido em rascunho, **When** o vendedor o marca como enviado, **Then** o status
   muda para "enviado" localmente e fica "pendente" até o servidor confirmar.
5. **Given** um pedido enviado ou faturado, **When** o vendedor o abre, **Then** não consegue
   editá-lo e não vê transições que seu perfil não pode fazer.
6. **Given** um pedido sendo montado offline, **When** o vendedor vê o total, **Then** o valor é
   calculado com os preços conhecidos no aparelho e identificado como estimado até sincronizar.

---

### User Story 4 - Sincronização automática (Priority: P2)

Quando a conexão volta, as pendências são enviadas sozinhas, sem ação do vendedor, na ordem em
que foram feitas. Falhas temporárias não perdem dados: a pendência espera e é reenviada.

**Why this priority**: sem sincronização o trabalho offline não chega ao servidor; depende das
histórias P1 (R6).

**Independent Test**: criar e editar pedidos em modo avião, desligar o modo avião e verificar,
sem tocar no app, que todos passam a "sincronizado" e existem no servidor.

**Acceptance Scenarios**:

1. **Given** pendências salvas, **When** a conexão volta com o app aberto, **Then** o envio
   começa sozinho e cada pedido passa a "sincronizado" ao ser aceito.
2. **Given** várias pendências do mesmo pedido, **When** são enviadas, **Then** chegam ao
   servidor na ordem em que foram feitas.
3. **Given** uma falha temporária (sem rede, servidor indisponível, limite de requisições),
   **When** o envio falha, **Then** a pendência é mantida e reenviada mais tarde, com intervalo
   crescente entre tentativas.
4. **Given** pendências e o app fechado, **When** o app é reaberto com conexão, **Then** o envio
   é retomado.
5. **Given** que o servidor recusa a sessão durante o envio, **When** isso acontece, **Then** o
   envio para, nenhuma pendência é perdida e o vendedor é levado ao login.
6. **Given** que o servidor recusa uma pendência por dado inválido (ex.: produto removido),
   **When** isso acontece, **Then** o pedido mostra o motivo e aguarda o vendedor corrigir ou
   descartar a alteração; as pendências de outros pedidos continuam sendo enviadas.

---

### User Story 5 - Resolver conflitos (Priority: P2)

Se o pedido foi alterado no servidor depois que o vendedor o leu, o servidor recusa o envio por
conflito. O pedido fica "em conflito" e o vendedor escolhe entre **"manter a minha"** (reenvia
sua versão sobre a atual do servidor) ou **"usar a do servidor"** (descarta a alteração local).
Depois disso, o pedido volta a ficar sincronizado.

**Why this priority**: conflitos são raros, mas sem tratamento deixam o pedido travado ou
sobrescrevem dados em silêncio (R8).

**Independent Test**: alterar um pedido no aparelho offline, alterar o mesmo pedido no servidor,
reconectar e exercitar as duas escolhas.

**Acceptance Scenarios**:

1. **Given** que o servidor recusa uma pendência por versão desatualizada, **When** isso
   acontece, **Then** o pedido aparece "em conflito" e as demais pendências dele ficam retidas
   até a escolha; outros pedidos continuam sincronizando.
2. **Given** um pedido em conflito, **When** o vendedor o abre, **Then** vê a sua versão e a do
   servidor (cliente, itens, observação, status) para comparar.
3. **Given** um pedido em conflito, **When** escolhe "manter a minha", **Then** sua versão é
   reenviada sobre a versão atual do servidor e, se aceita, o pedido fica "sincronizado".
4. **Given** um pedido em conflito, **When** escolhe "usar a do servidor", **Then** a alteração
   local é descartada, o pedido passa a mostrar a versão do servidor e fica "sincronizado".
5. **Given** que o pedido não está mais em rascunho no servidor (ex.: já foi enviado ou
   faturado), **When** o conflito aparece, **Then** só "usar a do servidor" é oferecido, com a
   explicação de que o pedido não aceita mais alterações.

---

### Edge Cases

- **Pedido criado offline e editado antes de sincronizar**: as edições são incorporadas à
  criação; o servidor recebe o pedido já na forma final, e o vendedor nunca vê duplicatas.
- **Pedido criado offline e enviado (status) antes de sincronizar**: primeiro o pedido é criado,
  depois o status muda, na ordem.
- **Sessão expirando no meio da sincronização**: o envio para na pendência atual, que continua
  na fila; nada é marcado como sincronizado sem confirmação do servidor; após novo login, o envio
  recomeça daquela pendência.
- **Conflito com várias pendências do mesmo pedido**: todas ficam retidas até a escolha;
  "manter a minha" envia o estado final local; "usar a do servidor" descarta todas.
- **App fechado com pendências**: nada se perde; o envio retoma na próxima abertura com conexão.
- **Falhas repetidas de envio**: a pendência nunca é descartada automaticamente; o intervalo
  entre tentativas cresce até um limite, e o vendedor pode pedir "tentar agora".
- **Resposta perdida após a criação**: se o servidor criou o pedido mas a confirmação não chegou,
  o reenvio pode gerar um pedido duplicado (limitação aceita; ver Assumptions).
- **Itens nunca baixados**: um pedido do servidor cujos itens ainda não foram baixados não pode
  ser editado offline; o app explica que é preciso conexão uma vez.
- **Cliente ou produto removido no servidor**: some das opções de seleção na próxima
  atualização; pedidos pendentes que o usavam caem no caso de recusa por dado inválido.
- **Logout manual com pendências**: o app avisa quantas pendências existem; se o vendedor
  confirmar, sai sem apagar pedidos nem pendências.
- **Outro usuário entra no mesmo aparelho**: as pendências de um usuário nunca são enviadas com
  a sessão de outro; ficam guardadas até o dono entrar de novo.
- **Pedido excluído no servidor**: ao atualizar, deixa de aparecer; se havia pendência local,
  o vendedor é avisado e a alteração só é descartada quando ele confirma.

## Requirements *(mandatory)*

### Functional Requirements

**Sessão (R1, R2)**

- **FR-001**: O sistema DEVE autenticar o vendedor com e-mail e senha do usuário do app.
- **FR-002**: Em execução, o sistema DEVE guardar a chave de acesso do candidato e a sessão do
  usuário apenas em armazenamento protegido do aparelho, sem exibi-las nem registrá-las em logs.
  A chave vem do build e nunca é informada nem editada no app.
- **FR-003**: Ao receber recusa de sessão (expirada ou inválida), o sistema DEVE descartar apenas
  a sessão e levar ao login, preservando todos os pedidos locais e a fila de pendências.
- **FR-004**: Após novo login, o sistema DEVE retomar automaticamente o envio das pendências do
  mesmo usuário.
- **FR-005**: O sistema DEVE informar ao vendedor, em pt-BR, credenciais inválidas e bloqueio
  temporário por excesso de tentativas, com o tempo de espera.

**Consulta (R3, R5, R7)**

- **FR-006**: A lista e o detalhe de pedidos DEVEM exibir somente dados guardados no aparelho; o
  servidor apenas atualiza esses dados.
- **FR-007**: A lista DEVE ser paginada com rolagem infinita, ordenada do mais novo para o mais
  antigo, buscando novas páginas do servidor quando houver conexão.
- **FR-008**: A lista DEVE exibir estados de carregamento, erro (com "tentar de novo") e vazio.
- **FR-009**: Cada pedido DEVE exibir a situação de sincronização: sincronizado, pendente ou em
  conflito.
- **FR-010**: O sistema DEVE mostrar, para cada pedido, cliente, status (rascunho, enviado,
  faturado), total, data e, no detalhe, itens e observação.
- **FR-011**: O sistema DEVE permitir atualizar a lista manualmente, sem sobrescrever alterações
  locais pendentes.

**Criação e edição (R4, R5)**

- **FR-012**: O vendedor DEVE poder criar um pedido com 1 cliente, de 1 a 100 itens (produto e
  quantidade de 1 a 9.999) e observação opcional de até 1.000 caracteres, com ou sem conexão.
- **FR-013**: O vendedor DEVE poder editar cliente, itens e observação apenas de pedidos em
  rascunho.
- **FR-014**: O sistema DEVE oferecer apenas as transições de status permitidas ao perfil
  logado: rascunho → enviado (vendedor dono ou administrador) e enviado → faturado (somente
  administrador).
- **FR-015**: Clientes e produtos DEVEM ser baixados para o aparelho quando houver conexão e ser
  apenas selecionáveis; só produtos ativos podem ser adicionados.
- **FR-016**: Toda alteração do vendedor e a respectiva pendência DEVEM ser salvas juntas: ou as
  duas persistem, ou nenhuma.
- **FR-017**: O total de um pedido não sincronizado DEVE ser calculado com os preços conhecidos e
  marcado como estimado; após a sincronização prevalecem os valores do servidor.

**Sincronização (R6)**

- **FR-018**: O sistema DEVE enviar as pendências automaticamente quando houver conexão e sessão
  válida, inclusive ao abrir o app, sem ação do vendedor.
- **FR-019**: Pendências do mesmo pedido DEVEM ser enviadas na ordem em que foram feitas.
- **FR-020**: Falhas temporárias DEVEM manter a pendência e reagendar o envio com intervalo
  crescente; nenhuma pendência é descartada automaticamente.
- **FR-021**: Recusa por dado inválido DEVE reter apenas as pendências daquele pedido, mostrar o
  motivo e permitir ao vendedor corrigir ou descartar a alteração.
- **FR-022**: Pendências DEVEM ser enviadas somente com a sessão do usuário que as criou.

**Conflitos (R8)**

- **FR-023**: Recusa por conflito DEVE marcar o pedido como "em conflito" e reter as pendências
  dele até a escolha do vendedor, sem bloquear os demais pedidos.
- **FR-024**: O vendedor DEVE poder comparar sua versão com a do servidor e escolher entre
  "manter a minha" e "usar a do servidor".
- **FR-025**: "Manter a minha" DEVE reenviar o estado final local com base na versão atual do
  servidor; "usar a do servidor" DEVE substituir o pedido local pela versão do servidor e
  descartar as pendências dele.
- **FR-026**: Quando o pedido não aceita mais alterações no servidor, o sistema DEVE oferecer
  apenas "usar a do servidor", explicando o motivo.

**Geral**

- **FR-027**: Todos os textos de interface DEVEM estar em português do Brasil.
- **FR-028**: Logout manual DEVE avisar sobre pendências existentes e nunca apagar pedidos nem
  pendências.

### Key Entities *(include if feature involves data)*

- **Usuário do app**: quem usa o app; nome, e-mail e perfil (vendedor ou administrador). O
  vendedor vê só os próprios pedidos; o administrador vê todos.
- **Sessão**: credencial temporária do usuário (validade definida pelo servidor, sem renovação).
- **Cliente**: pessoa jurídica atendida; nome, CNPJ, cidade, UF e telefone. Somente leitura.
- **Produto**: item vendável; SKU, nome, unidade (UN, BOX, KG), preço e se está ativo. Somente
  leitura.
- **Pedido**: cliente, vendedor, status (rascunho, enviado, faturado), observação, total, versão
  (para detectar conflitos), datas de criação e atualização e situação de sincronização.
- **Item do pedido**: produto, quantidade, preço unitário e total do item, com o nome e o preço
  gravados no momento da criação/edição.
- **Pendência**: alteração local aguardando envio (criar, editar ou mudar status); pertence a um
  pedido e a um usuário, tem ordem, número de tentativas e último erro.
- **Conflito**: par versão local × versão do servidor de um pedido, aguardando a escolha do
  vendedor.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Com o aparelho sem conexão, o vendedor consegue abrir a lista, criar um pedido com
  3 itens e salvá-lo em menos de 2 minutos.
- **SC-002**: Em 100% dos testes de expiração de sessão, nenhum pedido local e nenhuma pendência
  são perdidos.
- **SC-003**: Ao voltar a conexão, 100% das pendências sem conflito chegam ao servidor sem ação do
  vendedor, e a primeira começa a ser enviada em até 30 segundos.
- **SC-004**: Todo pedido exibe a situação de sincronização correta em 100% dos casos de teste
  (sincronizado, pendente, em conflito).
- **SC-005**: A lista abre exibindo pedidos guardados em até 1 segundo, com ou sem conexão, e a
  rolagem de 100 pedidos acontece sem travamentos perceptíveis.
- **SC-006**: Em um conflito, o vendedor resolve o pedido com no máximo 2 toques a partir da
  lista.
- **SC-007**: Fechar o app à força com pendências e reabri-lo resulta em 0 pendências perdidas.

## Assumptions

- O público principal é o vendedor; um administrador também pode usar o app e, nesse caso, vê
  todos os pedidos e pode faturar pedidos enviados (confirmado em 2026-12-08).
- A chave de acesso do candidato é configurada pelo desenvolvedor na preparação do ambiente; o
  vendedor só informa e-mail e senha.
- Fora de escopo: cadastro e edição de clientes, produtos e usuários no app (feitos direto no
  servidor); exclusão de pedidos (não exigida pelo R4); filtros e busca na lista de pedidos
  (confirmado em 2026-12-08).
- A sessão do servidor tem validade fixa e não pode ser renovada; ao expirar, só um novo login
  resolve.
- O servidor define o identificador do pedido na criação; pedidos criados offline usam um
  identificador local até serem aceitos pelo servidor.
- O servidor não oferece proteção contra criação duplicada; uma criação cuja confirmação se
  perdeu pode gerar duplicata. Risco aceito e registrado no README
  (confirmado em 2026-12-08).
- O preço de cada item é definido pelo servidor no momento da criação/edição; o total exibido
  offline é estimado.
- A lista do servidor não traz os itens; eles são baixados ao abrir o pedido com conexão e ficam
  guardados para uso offline.
- A sincronização automática acontece com o app aberto (em primeiro plano); envio em segundo plano
  com o app fechado está fora de escopo
  (confirmado em 2026-12-08).
- Requisitos técnicos R9–R12 (gerenciamento de estado, migrations do banco, testes e README) são
  tratados no plano, não nesta especificação.
