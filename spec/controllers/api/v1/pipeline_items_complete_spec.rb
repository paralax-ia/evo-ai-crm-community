# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Api::V1::PipelineItemsController, type: :controller do
  let(:user) { User.create!(email: 'pipeline-complete-spec@example.com', name: 'Spec User') }
  let(:pipeline) do
    Pipeline.create!(name: 'Orders Pipeline', pipeline_type: 'sales', created_by: user)
  end
  let!(:stage_one) { PipelineStage.create!(pipeline: pipeline, name: 'New Order', position: 1) }
  let(:contact) { Contact.create!(name: 'Anero Customer', email: 'anero@example.com') }
  let(:channel) { Channel::WebWidget.create!(website_url: 'https://anero.example.com') }
  let(:inbox) { Inbox.create!(name: 'Test Inbox', channel: channel) }
  let(:contact_inbox) { ContactInbox.create!(inbox: inbox, contact: contact, source_id: SecureRandom.hex(4)) }
  let(:conversation) do
    Conversation.create!(
      contact: contact,
      inbox: inbox,
      contact_inbox: contact_inbox,
      status: :open
    )
  end

  before do
    Current.user = user
    Current.service_authenticated = true
    Current.authentication_method = 'service_token'

    allow(controller).to receive(:authenticate_request!).and_return(true)
    allow(controller).to receive(:authorize).and_return(true)
    allow(controller).to receive(:pundit_user).and_return({ user: user, account_user: nil })
  end

  after { Current.reset }

  describe 'POST #complete' do
    context 'when the pipeline item is linked to an open conversation' do
      let!(:pipeline_item) do
        PipelineItem.create!(
          pipeline: pipeline,
          pipeline_stage: stage_one,
          conversation: conversation,
          assigned_by: user
        )
      end

      it 'Business Rule: completes the pipeline item and resolves the linked conversation by default' do
        post :complete, params: {
          pipeline_id: pipeline.id,
          id: pipeline_item.id
        }

        expect(response).to have_http_status(:ok)
        expect(pipeline_item.reload.completed_at).not_to be_nil
        expect(conversation.reload.status).to eq('resolved')

        json = response.parsed_body
        expect(json['data']['completed_at']).not_to be_nil
      end

      it 'Business Rule: allows creating a new active card for the same conversation after completion' do
        post :complete, params: {
          pipeline_id: pipeline.id,
          id: pipeline_item.id
        }
        expect(response).to have_http_status(:ok)

        new_item = PipelineItem.create!(
          pipeline: pipeline,
          pipeline_stage: stage_one,
          conversation: conversation,
          assigned_by: user
        )
        expect(new_item).to be_persisted
        expect(new_item.completed_at).to be_nil
      end

      it 'Business Rule: completes the card without resolving the conversation when resolve_conversation is false' do
        post :complete, params: {
          pipeline_id: pipeline.id,
          id: pipeline_item.id,
          resolve_conversation: false
        }

        expect(response).to have_http_status(:ok)
        expect(pipeline_item.reload.completed_at).not_to be_nil
        expect(conversation.reload.status).to eq('open')
      end

      it 'Business Rule: is idempotent when called on an already completed item' do
        original_time = 1.hour.ago.change(usec: 0)
        pipeline_item.update!(completed_at: original_time)

        post :complete, params: {
          pipeline_id: pipeline.id,
          id: pipeline_item.id
        }

        expect(response).to have_http_status(:ok)
        expect(pipeline_item.reload.completed_at.change(usec: 0)).to eq(original_time)
      end
    end

    context 'when the pipeline item is contact-only (no conversation)' do
      let!(:contact_item) do
        PipelineItem.create!(
          pipeline: pipeline,
          pipeline_stage: stage_one,
          contact: contact,
          assigned_by: user
        )
      end

      it 'Business Rule: completes the contact-only item without errors' do
        post :complete, params: {
          pipeline_id: pipeline.id,
          id: contact_item.id
        }

        expect(response).to have_http_status(:ok)
        expect(contact_item.reload.completed_at).not_to be_nil
      end
    end
  end

  describe 'POST #reopen' do
    let!(:completed_item) do
      PipelineItem.create!(
        pipeline: pipeline,
        pipeline_stage: stage_one,
        conversation: conversation,
        assigned_by: user,
        completed_at: 1.hour.ago
      )
    end

    it 'Business Rule: clears completed_at when no other active item exists for the same conversation' do
      post :reopen, params: {
        pipeline_id: pipeline.id,
        id: completed_item.id
      }

      expect(response).to have_http_status(:ok)
      expect(completed_item.reload.completed_at).to be_nil
    end

    it 'Business Rule: returns 422 when another active item already exists for the same conversation in the pipeline' do
      PipelineItem.create!(
        pipeline: pipeline,
        pipeline_stage: stage_one,
        conversation: conversation,
        assigned_by: user
      )

      post :reopen, params: {
        pipeline_id: pipeline.id,
        id: completed_item.id
      }

      expect(response).to have_http_status(:unprocessable_entity)
      expect(completed_item.reload.completed_at).not_to be_nil
    end
  end
end
