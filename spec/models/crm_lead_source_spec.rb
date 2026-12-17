require 'rails_helper'

RSpec.describe CrmLeadSource do
  let(:account) { create(:account) }
  let(:source) { build(:crm_lead_source, account: account) }

  describe 'defaults' do
    it 'is created switched off, with a long secure token and no mapping' do
      source.save!

      expect(source.active).to be(false)
      expect(source.token.length).to be >= 32
      expect(source.token).to match(/\A[a-zA-Z0-9]+\z/)
      expect(source.field_mapping).to eq({})
      expect(source.labels).to eq([])
      expect(source.received_count).to eq(0)
    end

    it 'builds the public url from FRONTEND_URL' do
      source.save!

      with_modified_env FRONTEND_URL: 'https://app.example.com/' do
        expect(source.public_url).to eq("https://app.example.com/crm/leads/#{source.token}")
      end
    end

    it 'gives a new token on regenerate_token!' do
      source.save!
      old_token = source.token

      source.regenerate_token!

      expect(source.reload.token).not_to eq(old_token)
      expect(source.token.length).to be >= 32
    end
  end

  describe 'validations' do
    it 'requires a name, unique per account without case' do
      create(:crm_lead_source, account: account, name: 'Site')

      expect(build(:crm_lead_source, account: account, name: ' site ')).not_to be_valid
      expect(build(:crm_lead_source, account: account, name: '')).not_to be_valid
      expect(build(:crm_lead_source, name: 'Site')).to be_valid
    end

    it 'needs no funnel, stage, inbox or assignee (they live in the lead rules)' do
      expect(build(:crm_lead_source, account: account)).to be_valid
    end

    it 'keeps labels lower case and accepts only labels of the account' do
      create(:label, account: account, title: 'site')
      create(:label, title: 'outra')

      valid = build(:crm_lead_source, account: account, labels: [' Site ', 'site'])
      expect(valid).to be_valid
      expect(valid.labels).to eq(['site'])
      expect(build(:crm_lead_source, account: account, labels: ['outra'])).not_to be_valid
    end

    it 'accepts mappings only for the known fields, with a field name each' do
      valid = build(:crm_lead_source, account: account,
                                      field_mapping: { 'email' => ' contact.email ', 'phone' => '', 'notes' => 'mensagem' })
      expect(valid).to be_valid
      expect(valid.field_mapping).to eq('email' => 'contact.email', 'notes' => 'mensagem')

      expect(build(:crm_lead_source, account: account, field_mapping: { 'cpf' => 'cpf' })).not_to be_valid
      expect(build(:crm_lead_source, account: account, field_mapping: { 'email' => 'a b' })).not_to be_valid
      expect(build(:crm_lead_source, account: account, field_mapping: { 'email' => { 'x' => 1 } })).not_to be_valid
    end
  end

  describe '#paths_for' do
    it 'tries the mapped path before the common keys' do
      source.field_mapping = { 'email' => 'contato.mail' }

      expect(source.paths_for('email').first(3)).to eq(%w[contato.mail email e-mail])
      expect(source.paths_for('phone')).to include('telefone', 'whatsapp')
      expect(source.paths_for('name')).to include('nome')
      expect(source.paths_for('notes')).to include('mensagem', 'message')
    end
  end

  describe '#rules' do
    it 'lists the active rules of the source first, then the ones for any source' do
      any = create(:crm_lead_rule, account: account, condition_type: 'lead_source', any_lead_source: true)
      source.save!
      own = create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: source)
      create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: source, active: false)
      create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: create(:crm_lead_source, account: account))
      create(:crm_lead_rule, condition_type: 'lead_source', any_lead_source: true)

      expect(source.rules.to_a).to eq([own, any])
      expect(source.linked_rules.count).to eq(3)
    end
  end

  describe 'when the old funnel is deleted' do
    it 'keeps the source' do
      funnel = create(:crm_funnel, :with_stages, account: account)
      source.save!
      source.update_columns(funnel_id: funnel.id) # rubocop:disable Rails/SkipsModelValidations

      funnel.destroy!

      expect(source.reload.funnel_id).to be_nil
    end
  end
end
