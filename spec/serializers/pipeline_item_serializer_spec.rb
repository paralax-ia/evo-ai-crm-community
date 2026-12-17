# frozen_string_literal: true

require 'rails_helper'

RSpec.describe PipelineItemSerializer do
  describe '.serialize and .latest_notes_for (SPEC-026)' do
    let(:item_id) { SecureRandom.uuid }
    let(:stage_id) { SecureRandom.uuid }
    let(:pipeline_id) { SecureRandom.uuid }
    let(:stage_movements_assoc) { instance_double(ActiveRecord::Associations::CollectionAssociation, loaded?: false) }
    let(:stage_movements_rel) { double('StageMovementsRelation') }
    let(:pipeline_item) do
      instance_double(
        PipelineItem,
        id: item_id,
        pipeline_id: pipeline_id,
        pipeline_stage_id: stage_id,
        conversation_id: nil,
        contact_id: 42,
        contact: nil,
        conversation: nil,
        lead?: true,
        custom_fields: { 'conversation_summary' => 'Cliente procura SUV automático.' },
        entered_at: Time.current,
        completed_at: nil,
        days_in_pipeline: 1,
        days_in_current_stage: 1,
        created_at: Time.current,
        updated_at: Time.current
      )
    end

    before do
      allow(pipeline_item).to receive(:association).with(:stage_movements).and_return(stage_movements_assoc)
      allow(pipeline_item).to receive(:stage_movements).and_return(stage_movements_rel)
    end

    it 'uses precomputed notes_by_item without querying stage_movements' do
      result = described_class.serialize(
        pipeline_item,
        notes_by_item: { item_id => 'Cliente pediu orçamento de Corolla 2021.' }
      )

      expect(result[:notes]).to eq('Cliente pediu orçamento de Corolla 2021.')
      expect(pipeline_item).not_to have_received(:stage_movements)
    end

    it 'falls back to querying latest non-blank stage movement when notes_by_item is not provided' do
      ordered_rel = double('OrderedRel')
      limited_rel = double('LimitedRel')
      allow(stage_movements_rel).to receive(:where).and_return(stage_movements_rel)
      allow(stage_movements_rel).to receive(:not).with(notes: [nil, '']).and_return(stage_movements_rel)
      allow(stage_movements_rel).to receive(:order).with(created_at: :desc, id: :desc).and_return(ordered_rel)
      allow(ordered_rel).to receive(:limit).with(1).and_return(limited_rel)
      allow(limited_rel).to receive(:pick).with(:notes).and_return('Observação salva no movimento.')

      result = described_class.serialize(pipeline_item)

      expect(result[:notes]).to eq('Observação salva no movimento.')
    end

    it 'returns empty hash from latest_notes_for when items is empty' do
      expect(described_class.latest_notes_for([])).to eq({})
    end
  end
end
