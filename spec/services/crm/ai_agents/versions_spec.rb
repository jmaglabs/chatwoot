# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::AiAgents::Versions do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:crm_ai_agent, account: account, instructions: 'Antigas') }
  let(:versions) { described_class.new(agent, user: admin) }

  def sources
    agent.versions.order(:number).pluck(:number, :source)
  end

  describe '#save_draft!' do
    it 'keeps the change aside and the published configuration as it was' do
      versions.save_draft!('instructions' => 'Novas', 'route_agent_ids' => [])

      agent.reload
      expect(agent).to have_attributes(instructions: 'Antigas', draft_saved_by: admin, draft_base_version: 1, published_version: 1)
      expect(agent.draft).to include('instructions' => 'Novas', 'name' => agent.name)
      expect(sources).to eq([[1, 'initial']])
    end

    it 'has no draft when nothing is different' do
      versions.save_draft!('instructions' => 'Novas')
      versions.save_draft!('instructions' => 'Antigas ')

      expect(agent.reload.draft).to be_nil
    end

    it 'refuses an invalid draft and keeps the previous one' do
      versions.save_draft!('instructions' => 'Novas')

      expect { versions.save_draft!('name' => '') }.to raise_error(ActiveRecord::RecordInvalid)
      expect { versions.save_draft!('route_agent_ids' => [create(:crm_ai_agent).id]) }.to raise_error(ActiveRecord::RecordInvalid)
      expect(agent.reload.draft).to include('instructions' => 'Novas')
    end

    it 'keeps the choice of the knowledge base aside, and publishes it' do
      item = create(:crm_knowledge_item, account: account)
      versions.save_draft!('knowledge_scope' => 'selected', 'knowledge_item_ids' => [item.id])

      expect(agent.reload).to have_attributes(knowledge_scope: 'all', knowledge_item_ids: [])
      versions.publish!
      expect(agent.reload).to have_attributes(knowledge_scope: 'selected', knowledge_item_ids: [item.id], draft: nil)
      expect(agent.versions.newest_first.first.changes_from(agent.versions.find_by(number: 1))).to eq(%w[knowledge_scope knowledge_item_ids])
      expect { versions.save_draft!('knowledge_item_ids' => []) }.to raise_error(ActiveRecord::RecordInvalid)
    end

    it 'keeps what the agent reads besides text aside, publishes it and brings it back' do
      versions.save_draft!('hear_audio' => true, 'see_images' => true, 'read_pdfs' => true, 'see_videos' => true)
      expect(agent.reload).to have_attributes(hear_audio: false, see_images: false)
      expect(agent.draft).to include('hear_audio' => true, 'see_images' => true)

      versions.publish!
      expect(agent.reload).to have_attributes(hear_audio: true, see_images: true, read_pdfs: true, see_videos: true, draft: nil)

      versions.restore!(agent.versions.find_by!(number: 1))
      expect(agent.reload).to have_attributes(hear_audio: false, see_images: false)
    end

    it 'restores a version saved before audios and photos existed' do
      versions.publish!('hear_audio' => true)
      old = agent.versions.find_by!(number: 1)
      old.update_columns(config: old.config.except('hear_audio', 'see_images', 'read_pdfs', 'see_videos')) # rubocop:disable Rails/SkipsModelValidations

      versions.restore!(old)
      expect(agent.reload).to have_attributes(instructions: 'Antigas', hear_audio: false, see_images: false, read_pdfs: false, see_videos: false)
    end

    it 'keeps asking the team when publishing a draft saved before the choice existed' do
      versions.save_draft!('instructions' => 'Novas')
      agent.update_columns(draft: agent.draft.except('action_autonomy')) # rubocop:disable Rails/SkipsModelValidations

      versions.publish!(Crm::AiAgents::Config.without_gone(agent, agent.draft))

      expect(agent.reload).to have_attributes(instructions: 'Novas', action_autonomy: 'ask', draft: nil)
    end

    it 'works when the published agent names somebody who left the account' do
      agent.update_columns(handoff_assignee_id: create(:user).id) # rubocop:disable Rails/SkipsModelValidations

      versions.save_draft!('handoff_assignee_id' => nil)
      versions.publish!

      expect(agent.reload.handoff_assignee_id).to be_nil
    end
  end

  describe '#publish!' do
    it 'puts the draft in use as a new version, with its routes' do
      target = create(:crm_ai_agent, account: account)
      versions.save_draft!('instructions' => 'Novas', 'route_agent_ids' => [target.id])
      versions.publish!

      agent.reload
      expect(agent).to have_attributes(instructions: 'Novas', draft: nil, draft_saved_at: nil, published_version: 2)
      expect(agent.route_targets).to eq([target])
      expect(sources).to eq([[1, 'initial'], [2, 'published']])
      expect(agent.versions.newest_first.first).to have_attributes(user: admin)
      expect(agent.versions.newest_first.first.changes_from(agent.versions.find_by(number: 1))).to eq(%w[instructions route_agent_ids])
    end

    it 'publishes the fields received and adds no version when nothing changed' do
      versions.publish!('instructions' => 'Novas')
      versions.publish!('instructions' => 'Novas')

      expect(sources).to eq([[1, 'initial'], [2, 'published']])
    end

    it 'keeps only the last versions' do
      stub_const("#{described_class}::KEPT", 2)
      3.times { |index| versions.publish!('instructions' => "Texto #{index}") }

      expect(agent.versions.order(:number).pluck(:number)).to eq([3, 4])
    end
  end

  describe '#restore!' do
    it 'publishes the old version again and keeps the draft' do
      versions.publish!('instructions' => 'Novas')
      versions.save_draft!('instructions' => 'Rascunho')

      expect(versions.restore!(agent.versions.find_by(number: 1))).to eq([])
      expect(agent.reload).to have_attributes(instructions: 'Antigas', published_version: 3, draft_base_version: 2)
      expect(agent.draft).to include('instructions' => 'Rascunho')
      expect(sources.last).to eq([3, 'restored'])
    end

    it 'leaves blank what no longer exists and says it' do
      team = create(:team, account: account)
      target = create(:crm_ai_agent, account: account)
      versions.publish!('handoff_team_id' => team.id, 'route_agent_ids' => [target.id])
      old = agent.versions.find_by(number: 2)
      versions.publish!('handoff_team_id' => nil, 'route_agent_ids' => [], 'instructions' => 'Novas')
      team.destroy!
      target.destroy!

      expect(versions.restore!(old)).to contain_exactly('handoff_team_id', 'route_agent_ids')
      expect(agent.reload).to have_attributes(handoff_team_id: nil, instructions: 'Antigas')
    end

    it 'brings back the hours and drops from the filters the labels and funnels that no longer exist' do
      label = create(:label, account: account, title: 'vip')
      funnel = create(:crm_funnel, account: account)
      week = Array.new(7) { { 'start' => '08:00', 'end' => '18:00' } }
      versions.publish!('schedule' => week, 'out_of_hours_message' => 'Já voltamos.',
                        'filters' => { 'keywords' => ['boleto'], 'include_labels' => ['vip'], 'exclude_funnel_ids' => [funnel.id] })
      old = agent.versions.find_by(number: 2)
      versions.publish!('schedule' => nil, 'out_of_hours_message' => nil, 'filters' => {})
      label.destroy!
      funnel.destroy!

      expect(versions.restore!(old)).to eq(['filters'])
      expect(agent.reload).to have_attributes(schedule: week, out_of_hours_message: 'Já voltamos.', filters: { 'keywords' => ['boleto'] })
    end

    it 'leaves the agent without a base, and says it, when nothing of the old choice is left' do
      item = create(:crm_knowledge_item, account: account)
      file = create(:crm_knowledge_file, account: account)
      versions.publish!('knowledge_scope' => 'selected', 'knowledge_item_ids' => [item.id], 'knowledge_file_ids' => [file.id])
      old = agent.versions.find_by(number: 2)
      versions.publish!('knowledge_scope' => 'all')
      item.destroy!

      expect(versions.restore!(old)).to eq(['knowledge_item_ids'])
      expect(agent.reload).to have_attributes(knowledge_scope: 'selected', knowledge_item_ids: [], knowledge_file_ids: [file.id])

      versions.publish!('knowledge_scope' => 'all')
      file.destroy!
      expect(versions.restore!(old)).to contain_exactly('knowledge_item_ids', 'knowledge_file_ids')
      expect(agent.reload).to have_attributes(knowledge_scope: 'selected', knowledge_item_ids: [], knowledge_file_ids: [])
    end

    it 'takes a version from before the choice as the whole base and says the old text stays out' do
      old = agent.versions.create!(number: 1, source: 'initial', config: { 'name' => 'Antes', 'knowledge' => 'Abrimos às 9h.' })
      agent.update!(published_version: 1)
      versions.publish!('knowledge_scope' => 'selected', 'knowledge_item_ids' => [create(:crm_knowledge_item, account: account).id])

      expect(versions.restore!(old)).to eq(['knowledge'])
      expect(agent.reload).to have_attributes(name: 'Antes', knowledge_scope: 'all', knowledge_item_ids: [])
      expect(old.reload.config['knowledge']).to eq('Abrimos às 9h.')
    end

    context 'when the account no longer has the key of the old provider' do
      include_context 'with CRM AI account key encryption'

      it 'keeps the provider and the model in use and says it' do
        agent
        create(:crm_ai_provider_key, account: account, provider: 'anthropic')
        versions.publish!('provider' => 'anthropic', 'model' => 'claude-haiku-4-5', 'instructions' => 'Novas')
        CrmAiProviderKey.for(account, 'openai')&.destroy!

        expect(versions.restore!(agent.versions.find_by(number: 1))).to contain_exactly('provider', 'model')
        expect(agent.reload).to have_attributes(provider: 'anthropic', model: 'claude-haiku-4-5', instructions: 'Antigas')
      end
    end
  end

  describe 'an approved instruction suggestion' do
    let(:suggestion) do
      create(:crm_knowledge_suggestion, account: account, kind: 'instruction', crm_ai_agent: agent, title: 'Prazo', content: 'Diga o prazo.')
    end

    it 'becomes a version and goes to the draft too' do
      versions.save_draft!('instructions' => 'Rascunho')
      suggestion.approve!(user: admin)

      agent.reload
      expect(agent.instructions).to eq("Antigas\n\nDiga o prazo.")
      expect(agent.draft['instructions']).to eq("Rascunho\n\nDiga o prazo.")
      expect(agent.draft_base_version).to eq(agent.published_version)
      expect(sources.last).to eq([2, 'suggestion'])
    end
  end
end
