# frozen_string_literal: true

require 'rails_helper'
require Rails.root.join('db/migrate/20261217213000_add_fields_to_crm_lead_sources')

RSpec.describe AddFieldsToCrmLeadSources do
  let(:account) { create(:account) }

  def migrate(direction)
    ActiveRecord::Migration.suppress_messages { described_class.migrate(direction) }
    [CrmLeadSource, CrmLeadSourceEvent, described_class::LeadSource].each(&:reset_column_information)
  end

  after { [CrmLeadSource, CrmLeadSourceEvent].each(&:reset_column_information) }

  context 'with sources created before the form fields' do
    before { migrate(:down) }

    it 'gives them the six current fields, on and optional, with the old form names' do
      old = described_class::LeadSource.create!(account_id: account.id, name: 'Site', token: SecureRandom.alphanumeric(36),
                                                active: true, field_mapping: { 'email' => 'contato.email', 'notes' => 'obs' })

      migrate(:up)

      source = CrmLeadSource.find(old.id)
      expect(source.require_contact_identity).to be(false)
      expect(source.form_fields.pluck('key')).to eq(%w[name email phone title value notes])
      expect(source.form_fields).to all(include('kind' => 'standard', 'enabled' => true, 'required' => false))
      expect(source.form_fields.to_h { |field| [field['key'], field['form_key']] })
        .to eq('name' => '', 'email' => 'contato.email', 'phone' => '', 'title' => '', 'value' => '', 'notes' => 'obs')
      expect(source.field_mapping).to eq('email' => 'contato.email', 'notes' => 'obs')
    end

    it 'keeps receiving leads with only a name, as before' do
      old = described_class::LeadSource.create!(account_id: account.id, name: 'Site', token: SecureRandom.alphanumeric(36),
                                                active: true)

      migrate(:up)
      result = Crm::LeadSources::Intake.new(CrmLeadSource.find(old.id), { 'nome' => 'Ana Teste' }, remote_ip: '203.0.113.1').perform

      expect(result).to be_ok
    end
  end

  it 'asks new sources for a name and an e-mail or a phone' do
    expect(create(:crm_lead_source, account: account).require_contact_identity).to be(true)
  end
end
