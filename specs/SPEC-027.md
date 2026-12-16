---
spec_id: SPEC-027
title: Lembretes Proativos de Consulta com Confirmação Interativa (Piloto paralax-support)
  - evo-ai-crm-community
parent_spec: SPEC-027
repo: paralax-ia/evo-ai-crm-community
task_id: task-3
wave: 1
branch: agent/spec-027-evo-ai-crm-community
tasks:
- id: task-3
  wave: 1
  branch: agent/spec-027-evo-ai-crm-community
  expected_version: N/A
product:
- paralax-support
- paralax-platform
capability: appointment-scheduling
status: IN_PROGRESS
---

# SPEC-027: Lembretes Proativos de Consulta com Confirmação Interativa (Piloto paralax-support) - evo-ai-crm-community

> **Parent Spec:** `SPEC-027` (SPEC-027-lembretes-proativos-consulta.md)  
> **Repositório Alvo:** `paralax-ia/evo-ai-crm-community`  
> **Subtarefa Principal:** `task-3` (Onda 1)  
> **Branch:** `agent/spec-027-evo-ai-crm-community`  
> **Status:** `IN_PROGRESS`

> [!IMPORTANT]
> Ao abrir o Pull Request via `gh pr create`, inclua obrigatoriamente `Closes #<issue_number>` no corpo do PR para encerramento automático da issue vinculada após o merge.

---

## 1. Contexto e Motivação

A agenda de consultas vive no Google Workspace, acessada via `google-calendar-agent` (`calendarList.list()`
+ `events.list()` por calendário e por dia, sob Domain-Wide Delegation). O passo de **criação** do evento
funciona: `create_appointment`, `cancel_appointment` e `reschedule_appointment` já operam. O passo
**posterior** não existe — criado o evento, ninguém avisa o paciente. O único caminho de comunicação
ativa disponível hoje é `notify_phone` (`paralax-evo-crm`), que dispara texto puro para um número avulso,
inadequado para lembrete de consulta porque não fecha o ciclo.

Em clínicas médicas o **no-show** é o custo operacional dominante da agenda ociosa, e o lembrete é uma
expectativa já estabelecida do paciente: não é abordagem nova a ser ensinada, é nudge que casa com
comportamento existente. O ganho maior, porém, vem da **confirmação de volta**, não do aviso: lembrete
apenas informativo reduz no-show parcialmente; lembrete com Confirmar / Reagendar / Cancelar devolve a
decisão ao paciente e libera a agenda com antecedência quando ele desiste.

O piloto acontece no `paralax-support` porque ele já tem a infraestrutura A2A do calendário montada
(`RemoteA2aAgent` do `paralax_calendar_agent` em `support/agent.py`), o `CRM_URL`/`CRM_TOKEN` já
injetados e o padrão declarativo de envs no `argocd`. A motivação por no-show se materializa na
generalização para os agentes de clínica; aqui o objetivo é fechar o ciclo técnico de ponta a ponta.

### Abordagens Consideradas
1. **Abordagem 1 (escolhida):** Kubernetes `CronJob` reutilizável no `argocd`
   (`base/appointment-reminder-cronjob/`, `schedule: "*/5 * * * *"`, `concurrencyPolicy: Forbid`)
   como relógio declarativo, disparando o endpoint de tick do agente (`POST /reminders/tick`) —
   reutilizável por qualquer agente futuro (`duo-dermato-support`, `customer-support-vehicles`, etc.)
   via overlay Kustomize, sem alterar o `evo-bot-runtime`. O `paralax-support` usa o sub-agente de
   calendário (A2A já existente) para listar as consultas na janela e o SDK `paralax-evo-crm` para
   despachar a mensagem interativa.
2. **Abordagem 2 (descartada):** Watch/push do Google Calendar (`events.watch`). Descartada por exigir
   canal HTTPS registrado, renovação de canais e novo contrato com o Google — custo desproporcional à
   cadência pretendida (lembrete é agregado, não instantâneo).
3. **Abordagem 3 (descartada):** Manter book de consultas em Redis no runtime, como segunda fonte de
   verdade. Descartada por duplicar estado de agenda — viola o `upstream_authoritative` da capability.

### Objetivos e Não-Objetivos
- **Objetivos:**
  - Descobrir consultas em janela temporal futura (`list_upcoming_appointments`) sem exagerar chamadas.
  - Disparar lembrete em janelas configuráveis, por padrão T-24h e T-2h.
  - Oferecer **botões interativos** (Confirmar / Reagendar / Cancelar) e reagir ao clique.
  - Ser **idempotente**: uma mesma consulta não recebe o mesmo lembrete duas vezes.
  - Ser **12-Factor**: janelas e flags via env do `argocd`, sem configuração versionada no código.
- **Não-Objetivos:**
  - Generalização para `duo-dermato-support`, `customer-support-vehicles` e demais agentes (spec seguinte).
  - Lembretes por e-mail, SMS ou push nativo.
  - Reengajamento de consulta já realizada ou já cancelada.

## 2. Escopo e Repositórios Afetados

> **Pré-requisito de Governança (PR separado, fora do escopo de implementação):**
> `capabilities/appointment-scheduling/capability.yaml` está hoje com `scope: product-specific`,
> `supported_products: [duo-dermato-support]`, `specs: []`, `runtime_contracts` poluídos com classes
> de CI/CD (`AstSensor`, `CICDValidator`, `Violation`, `RoutingResult`, `Diagnostic`, `Comparison`) e
> `downstream_consumers` só com `duo-dermato-support`. Antes do Gate 2 desta spec é necessário PR de
> saneamento que: (a) limpe `runtime_contracts`; (b) promova `scope` para `platform`; (c) inclua
> `paralax-support` em `supported_products` e `downstream_consumers`; (d) declare
> `appointment-scheduling` em `products/paralax-support.yaml`. Esse PR não se mistura com a
> implementação da SPEC-027.


### `paralax-ia/evo-ai-crm-community` (Onda 1)
- [ ] [Onda 1] Confirmar que `MessagesController#create` + `Messages::MessageBuilder` aceitam
      `content_type: "input_select"` e `content_attributes.items` de origem API (o builder já lê
      `content_attributes[:items]` e `evolution_go_service.rb::send_interactive_message` já roteia
      `input_select`; verificar a allowlist de `permitted_params`). Se não aceitar, incluir na allowlist.
- [ ] [Onda 1] Confirmar o retorno do clique: `Integrations::BotProcessorService` devolve
      `message.content_attributes['submitted_values'].first['value']` em `message.updated`.

## 4. Critérios de Aceitação (Gherkin)

- **Cenário 1: Lembrete na janela de 24h**
  - **Dado** uma consulta agendada para daqui a 24 horas (± tolerância) e `ENABLE_APPOINTMENT_REMINDERS=true`
  - **Quando** o ticker do `evo-bot-runtime` invocar a varredura
  - **Então** o paciente deve receber uma mensagem com os botões Confirmar, Reagendar e Cancelar.

- **Cenário 2: Lembrete na janela de 2h**
  - **Dado** a mesma consulta com o lembrete de 24h já enviado
  - **Quando** faltarem 2 horas (± tolerância)
  - **Então** um novo lembrete deve ser enviado na janela de 2h, distinto do de 24h.

- **Cenário 3: Idempotência**
  - **Dado** que o lembrete da janela de 24h já foi enviado para o `event_id`
  - **Quando** o ticker rodar novamente dentro da mesma janela
  - **Então** nenhuma nova mensagem deve ser enviada ao paciente.

- **Cenário 4: Confirmação pelo botão**
  - **Dado** um lembrete enviado com os três botões
  - **Quando** o paciente clicar em "Confirmar"
  - **Então** o sistema deve registrar nota interna de confirmação na conversa do CRM e responder ao paciente.

- **Cenário 5: Cancelamento pelo botão**
  - **Dado** um lembrete enviado
  - **Quando** o paciente clicar em "Cancelar"
  - **Então** o evento deve ser cancelado na agenda do médico via `cancel_appointment` e a nota interna
    deve registrar o cancelamento.

- **Cenário 6: Reagendamento pelo botão**
  - **Dado** um lembrete enviado
  - **Quando** o paciente clicar em "Reagendar"
  - **Então** o sistema deve iniciar o fluxo de disponibilidade (`check_availability`) e, escolhido o
    novo horário, chamar `reschedule_appointment`.

- **Cenário 7: Lembrete desativado**
  - **Dado** `ENABLE_APPOINTMENT_REMINDERS=false`
  - **Quando** o ticker rodar
  - **Então** nenhuma mensagem deve ser enviada e nenhuma consulta ao CRM deve ocorrer.

- **Cenário 8: Falha no envio interativo**
  - **Dado** que o envio com botões falha no provider
  - **Quando** o lembrete for despachado
  - **Então** o sistema deve cair para texto puro com instrução de resposta textual, sem abortar a varredura.

## 5. Plano de Rollout e Compatibilidade
- **Onda 1:** `google-calendar-agent` (release SemVer minor com a nova tool), `paralax-evo-crm`
  (`0.2.28`) e `evo-ai-crm-community` (ajuste de allowlist, se necessário).
- **Onda 2:** `paralax-support` e `evo-bot-runtime` consumindo as novas versões.
- **Onda 3:** `argocd` com envs em base + override em prod e bump de tag; feature flag
  `ENABLE_APPOINTMENT_REMINDERS=false` como default para deploy seguro, ligada manualmente em prod.
- **Compatibilidade:** todas as mudanças são aditivas. `send_message` e `list_appointments` permanecem
  inalterados. Rollback = desligar `ENABLE_APPOINTMENT_REMINDERS`.
