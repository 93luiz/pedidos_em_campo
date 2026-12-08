# Requisitos — Pedidos em Campo (Grupo Btz)

Desafio prático para Desenvolvedor Mobile Pleno. Flutter · Riverpod · Offline-first.
Este arquivo é o **enunciado de referência**; a especificação viva fica em `specs/` (Spec Kit).

## Contexto

A equipe de vendas visita clientes em regiões com internet instável. O app deve
permitir **consultar, criar e editar pedidos mesmo sem conexão**, com
**sincronização automática** quando a internet voltar.

## Informações do processo

- Prazo: 5 dias corridos
- Esforço estimado: 6 a 8 horas
- Entrega: repositório Git com README
- Avaliam também **como as decisões são tomadas e justificadas**. Dúvida no
  enunciado: registrar a interpretação no README e seguir em frente.
- Uso de IA: não houve oportunidade de confirmar com o recrutador. Decisão: usar, por entender que
  trabalhar bem com IA faz parte da atribuição de um programador, e declarar no README como foi
  usada (spec-driven development com Spec Kit).

## API

- Swagger: https://ws-teste-mobile.grupobtz.com.br/api/documentation
- Prefixo: `/api/v1`
- **X-Api-Key** identifica o candidato (todas as chamadas, menos a geração da chave).
- **Authorization: Bearer** identifica o usuário do app (sessão e pedidos).
- A API key **expira 5 dias após a emissão**: gerar só ao começar.
- `401` = chave ou token inválido/expirado → voltar ao login **sem perder dados locais**.

| Método | Endpoint | Uso | Auth |
|---|---|---|---|
| POST | /candidate/key | Troca CPF + senha pela chave | CPF + senha |
| GET | /candidate | Dados do candidato | X-Api-Key |
| GET·POST·DELETE | /candidate/users | Usuários do app (admin e vendedor) | X-Api-Key |
| GET·POST·PUT·DELETE | /candidate/customers | Clientes | X-Api-Key |
| GET·POST·PUT·DELETE | /candidate/products | Produtos | X-Api-Key |
| POST | /auth/login | Login; retorna o token | X-Api-Key |
| GET·POST | /auth/me · /auth/logout | Usuário logado e saída | X-Api-Key + Bearer |
| GET·POST·PUT·DELETE | /orders | Pedidos | X-Api-Key + Bearer |
| PATCH | /orders/{uuid}/status | Muda o status | X-Api-Key + Bearer |

Ordem para preparar o ambiente: gerar a chave → cadastrar 1 admin e 1 vendedor →
cadastrar clientes e produtos → login → criar pedidos.

## Obrigatórios

- [x] **R1** Login do usuário do app, com token e API key armazenados de forma segura
- [x] **R2** Token expirado (401): voltar ao login sem perder dados locais nem a fila de pendências
- [x] **R3** Lista paginada (scroll infinito) com estados de carregamento, erro e lista vazia
- [x] **R4** Criar, editar e mudar o status do pedido (cliente, itens e observação)
- [x] **R5** Funcionar offline: lista vem do SQLite; criar/editar sem internet salva localmente
- [x] **R6** Fila de sincronização: ao voltar a conexão, pendências enviadas automaticamente
- [x] **R7** Indicador por pedido: sincronizado · pendente · conflito
- [x] **R8** Tratar o 409: usuário escolhe entre "manter a minha" ou "usar a do servidor"
- [x] **R9** Riverpod para estado e injeção de dependência
- [x] **R10** Banco com pelo menos 2 versões de migration
- [x] **R11** Testes unitários de pelo menos 1 Notifier e 1 Repository
- [x] **R12** README: como rodar, arquitetura e decisões/trade-offs

## Onde cada requisito entra no Spec Kit

| Requisitos | Etapa | Observação |
|---|---|---|
| R1, R2 | `specify` (história P1: sessão) | Comportamento do usuário |
| R3, R5, R7 | `specify` (história P1: lista offline) | |
| R4 | `specify` (história P1: criar/editar/status) | |
| R6 | `specify` (história P2: sync) | |
| R8 | `specify` (história P2: conflito) | Depende do que o Swagger diz sobre o 409 |
| R9, R10, R11 | `constitution` + `plan` | Restrições técnicas |
| R12 | Fase final do `tasks` | README sai do `plan.md` e das interpretações |

## A confirmar no Swagger (resolvido no `/speckit.clarify`)

- [x] Campos do pedido (cliente, itens, observação, status, total?) e valores de `status`
- [x] Paginação de `GET /orders` (page/per_page? cursor?) e formato da resposta
- [x] O que dispara o `409` e o que o corpo traz
- [x] Como reenviar "manter a minha" (versão atualizada? header? PUT direto?)
- [x] Se o `uuid` do pedido pode ser gerado no cliente (essencial para criar offline)
- [x] Se clientes e produtos têm paginação
- [x] Tempo de vida do token do usuário e se há refresh

## Fora de escopo (decidido conscientemente)

- CRUD de clientes, produtos e usuários no app: são cadastrados direto na API
- Exclusão de pedidos: o R4 pede só criar, editar e mudar status
- Sincronização em segundo plano (app fechado): o envio acontece com o app aberto

## Checklist de entrega

- [x] `flutter analyze` sem avisos
- [x] `flutter test` passando
- [x] Fluxo completo testado em emulador/dispositivo, **incluindo modo avião** (Simulador iOS, cenários 1–12; o 12 em debug com dados mock, desempenho observado, não medido)
- [x] Nenhuma API key, senha ou token versionado (conferir histórico do git)
- [x] README preenchido (como rodar, onde configurar a API key, decisões, interpretações)
- [x] Sem `print`, código morto ou arquivos sobrando
- [x] Commits organizados
