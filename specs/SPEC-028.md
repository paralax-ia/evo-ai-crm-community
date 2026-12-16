---
spec_id: SPEC-028
title: Conclusão Rápida de Card no Pipeline com Resolução de Conversa e Filtro de
  Concluídos - evo-ai-crm-community
parent_spec: SPEC-028
repo: paralax-ia/evo-ai-crm-community
task_id: task-1
wave: 1
branch: agent/spec-028-evo-ai-crm-community
tasks:
- id: task-1
  wave: 1
  branch: agent/spec-028-evo-ai-crm-community
  expected_version: N/A
product:
- paralax-platform
- anero-cafe-support
capability: customer-relationship-management
status: IN_PROGRESS
---

# SPEC-028: Conclusão Rápida de Card no Pipeline com Resolução de Conversa e Filtro de Concluídos - evo-ai-crm-community

> **Parent Spec:** `SPEC-028` (SPEC-028-conclusao-card-pipeline-resolucao-conversa.md)  
> **Repositório Alvo:** `paralax-ia/evo-ai-crm-community`  
> **Subtarefa Principal:** `task-1` (Onda 1)  
> **Branch:** `agent/spec-028-evo-ai-crm-community`  
> **Status:** `IN_PROGRESS`

> [!IMPORTANT]
> Ao abrir o Pull Request via `gh pr create`, inclua obrigatoriamente `Closes #<issue_number>` no corpo do PR para encerramento automático da issue vinculada após o merge.

---

## 1. Contexto e Motivação

Equipes de operação que utilizam pipelines do CRM como fila de pedidos (como a operação da Anero Café no pipeline `Anero café - atendimento`) precisam de uma "saída fácil" para concluir um card assim que o pedido do cliente for despachado, removendo-o imediatamente da fila ativa sem perder o histórico.

Hoje o modelo `PipelineItem` em `evo-ai-crm-community` já possui toda a fundação de domínio para conclusão:
- Coluna `completed_at`, scopes `active` (`completed_at: nil`) e `completed`, além do callback `publish_pipeline_item_completed`.
- Índice único parcial em `(conversation_id, pipeline_id) WHERE completed_at IS NULL` e `(contact_id, pipeline_id) WHERE completed_at IS NULL`, permitindo que o mesmo cliente/conversa inicie um novo pedido no futuro após concluir o atual.
- Filtro `status=active|completed|all` já implementado em `Api::V1::PipelineItemsController#apply_filters`.

Entretanto, ainda não existem endpoints dedicados para concluir/reabrir um `PipelineItem`, nem ações de interface no Kanban para concluir um card (resolvendo a conversa vinculada) ou consultar os cards concluídos.

Esta especificação expõe o ciclo completo de conclusão/reabertura de cards de pipeline na API e na interface do Kanban para todos os tenants da plataforma.

## 2. Escopo e Repositórios Afetados


### `paralax-ia/evo-ai-crm-community`
- [ ] [Onda 1] Adicionar rotas member `post :complete` e `post :reopen` em `resources :pipeline_items` em `config/routes.rb`.
- [ ] [Onda 1] Implementar ações `complete` e `reopen` em `Api::V1::PipelineItemsController`, incluídas em `WRITE_ACTIONS` (autorizadas via `pipeline_items.update` / `PipelinePolicy#update_items?`) e `before_action :set_pipeline_item`.
- [ ] [Onda 1] Na ação `complete`, definir `completed_at = Time.current` de forma transacional; quando houver `conversation` vinculada e `resolve_conversation` não for explicitamente `false` (default `true`), atualizar o status da conversa para `resolved`.
- [ ] [Onda 1] Na ação `reopen`, limpar `completed_at = nil`, retornando erro de regra de negócio (`422`) caso já exista outro card ativo para a mesma conversa ou contato no mesmo pipeline.
- [ ] [Onda 1] Cobrir os novos endpoints, permissões, transação com resolução de conversa e conflito de unicidade com testes unitários/request (TDD com `Business Rule:`).

## 3. Contratos de Interface


### `paralax-ia/evo-ai-crm-community`
- **`POST /api/v1/pipelines/:pipeline_id/pipeline_items/:id/complete`**
  - **Autorização:** `pipeline_items.update` (`PipelinePolicy#update_items?`).
  - **Payload opcional (JSON):**
    ```json
    {
      "resolve_conversation": true
    }
    ```
  - **Comportamento:**
    - Se o card já estiver concluído (`completed_at.present?`), operação idempotente (retorna `200 OK` com o item serializado).
    - Caso contrário, em transação `ActiveRecord::Base.transaction`:
      1. Atualiza `completed_at: Time.current` no `PipelineItem` (dispara `publish_pipeline_item_completed`).
      2. Se `resolve_conversation != false` e `@pipeline_item.conversation.present?` e `!@pipeline_item.conversation.resolved?`, atualiza o status da conversa para `resolved`.
  - **Resposta (`200 OK`):**
    ```json
    {
      "data": { "id": "...", "completed_at": "2026-12-16T14:35:00Z", "..." : "..." },
      "message": "Pipeline item completed successfully"
    }
    ```

- **`POST /api/v1/pipelines/:pipeline_id/pipeline_items/:id/reopen`**
  - **Autorização:** `pipeline_items.update` (`PipelinePolicy#update_items?`).
  - **Comportamento:**
    - Limpa `completed_at: nil` no `PipelineItem`.
    - Se a validação de unicidade ativa falhar (já existe outro card ativo para a mesma conversa/contato neste pipeline), retorna `422 Unprocessable Entity` com `ApiErrorCodes::BUSINESS_RULE_VIOLATION`.
  - **Resposta (`200 OK`):**
    ```json
    {
      "data": { "id": "...", "completed_at": null, "..." : "..." },
      "message": "Pipeline item reopened successfully"
    }
    ```

## 4. Critérios de Aceitação (Gherkin)

- **Cenário 1: Concluir card ativo com conversa vinculada**
  - **Dado** um `PipelineItem` ativo (`completed_at: nil`) vinculado a uma conversa com status `open`
  - **Quando** um operador autorizado chama `POST /api/v1/pipelines/:pipeline_id/pipeline_items/:id/complete`
  - **Então** o card recebe `completed_at` preenchido, sai da listagem padrão (`status=active`), a conversa vinculada passa para status `resolved` e um novo card ativo pode ser criado futuramente para a mesma conversa neste pipeline.

- **Cenário 2: Concluir card sem resolver a conversa**
  - **Dado** um `PipelineItem` ativo vinculado a uma conversa `open`
  - **Quando** o endpoint `complete` é chamado com `{"resolve_conversation": false}`
  - **Então** o card recebe `completed_at` preenchido e a conversa permanece `open`.

- **Cenário 3: Reabrir card concluído sem conflito**
  - **Dado** um `PipelineItem` concluído (`completed_at` preenchido) sem outro card ativo para a mesma conversa/contato no pipeline
  - **Quando** um operador autorizado chama `POST /api/v1/pipelines/:pipeline_id/pipeline_items/:id/reopen`
  - **Então** `completed_at` volta a `nil` e o card reaparece na fila ativa do Kanban.

- **Cenário 4: Reabrir card concluído quando já existe outro card ativo**
  - **Dado** um `PipelineItem` concluído para uma conversa que já possui um novo card ativo no mesmo pipeline
  - **Quando** o endpoint `reopen` é chamado
  - **Então** a API retorna `422` (`BUSINESS_RULE_VIOLATION`) sem corromper o card ativo.

- **Cenário 5: Fluxo no Kanban (Concluir e Ver Concluídos)**
  - **Dado** que o operador está visualizando o Kanban de um pipeline no modo padrão (ativos)
  - **Quando** clica no botão **"Concluir"** de um card
  - **Então** o card desaparece imediatamente da fila ativa e, ao ativar o filtro **"Ver concluídos"**, o card aparece listado com opção de **"Reabrir"**.

## 5. Plano de Rollout e Compatibilidade

1. **Onda 1 (`evo-ai-crm-community`):** Merge do PR com os endpoints `complete` e `reopen` + testes TDD, e deploy da nova imagem do backend CRM. Compatibilidade 100% retrocompatível (apenas adição de rotas e ações).
2. **Onda 2 (`evo-ai-frontend-community`):** Merge do PR com o botão "Concluir", filtro "Ver concluídos" e ação "Reabrir" + testes unitários, e deploy do frontend SPA.
