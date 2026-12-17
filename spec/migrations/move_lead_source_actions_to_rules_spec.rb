# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261217180000_move_lead_source_actions_to_rules')

RSpec.describe MoveLeadSourceActionsToRules do
  let(:account) { create(:account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:admin) { create(:user, account: account, role: :administrator) }

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.migrate(direction) }
    [CrmLeadSource, CrmLeadRule, described_class::LeadSource, described_class::LeadRule].each(&:reset_column_information)
  end

  # Sources of that time accepted a lead with only a name (see the later
  # migration AddFieldsToCrmLeadSources).
  def old_source(name, **attributes)
    described_class::LeadSource.create!(account_id: account.id, name: name, token: SecureRandom.alphanumeric(36), active: true,
                                        require_contact_identity: false, **attributes)
  end

  after { [CrmLeadSource, CrmLeadRule].each(&:reset_column_information) }

  it 'clears the source when its funnel is deleted, and the rule references when the inbox or user is deleted' do
    keys = ActiveRecord::Base.connection.foreign_keys(:crm_lead_rules).map { |key| [key.column, key.on_delete] }
    expect(keys).to include(['target_inbox_id', :nullify], ['assignee_id', :nullify])
    source_keys = ActiveRecord::Base.connection.foreign_keys(:crm_lead_sources).map { |key| [key.column, key.on_delete] }
    expect(source_keys).to include(['funnel_id', :nullify], ['converted_rule_id', :nullify])
  end

  context 'when sources had funnel, stage, inbox and assignee' do
    before { migrate(:down) }

    it 'gives each one an equivalent rule, turned on, without deleting the old settings' do
      described_class::LeadRule.create!(account_id: account.id, name: 'SITE', condition_type: 'whatsapp_ad')
      source = old_source('Site', funnel_id: funnel.id, stage_id: funnel.stages.second.id, inbox_id: inbox.id,
                                  default_assignee_id: admin.id)

      migrate(:up)

      rule = CrmLeadRule.find_by!(lead_source_id: source.id)
      expect(rule).to have_attributes(name: 'Site (fonte)', active: true, condition_type: 'lead_source', any_lead_source: false,
                                      funnel_id: funnel.id, stage_id: funnel.stages.second.id, target_inbox_id: inbox.id,
                                      assignee_id: admin.id)
      expect(CrmLeadSource.find(source.id)).to have_attributes(converted_rule_id: rule.id, funnel_id: funnel.id,
                                                               stage_id: funnel.stages.second.id, inbox_id: inbox.id,
                                                               default_assignee_id: admin.id)
    end

    it 'keeps creating the same card for the converted source' do
      source = old_source('Formulário', funnel_id: funnel.id, stage_id: funnel.stages.second.id, inbox_id: inbox.id,
                                        default_assignee_id: admin.id)

      migrate(:up)
      result = Crm::LeadSources::Intake.new(CrmLeadSource.find(source.id), { 'nome' => 'Ana Teste' }, remote_ip: '203.0.113.1').perform

      expect(result.task).to have_attributes(funnel_id: funnel.id, stage_id: funnel.stages.second.id, assignee_id: admin.id)
      expect(result.conversation).to have_attributes(inbox_id: inbox.id)
    end
  end
end
