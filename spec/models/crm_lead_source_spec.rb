require 'rails_helper'

RSpec.describe CrmLeadSource do
  let(:account) { create(:account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:source) { build(:crm_lead_source, funnel: funnel, account: account) }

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
      create(:crm_lead_source, funnel: funnel, account: account, name: 'Site')

      expect(build(:crm_lead_source, funnel: funnel, account: account, name: ' site ')).not_to be_valid
      expect(build(:crm_lead_source, funnel: funnel, account: account, name: '')).not_to be_valid
      expect(build(:crm_lead_source, name: 'Site', funnel: create(:crm_funnel, :with_stages))).to be_valid
    end

    it 'requires a stage of the same funnel' do
      other_funnel = create(:crm_funnel, :with_stages, account: account)

      expect(build(:crm_lead_source, funnel: funnel, account: account, stage: nil)).not_to be_valid
      invalid = build(:crm_lead_source, funnel: funnel, account: account, stage: other_funnel.stages.first)
      expect(invalid).not_to be_valid
      expect(invalid.errors[:stage]).to be_present
    end

    it 'refuses a funnel of another account' do
      other_funnel = create(:crm_funnel, :with_stages)

      invalid = build(:crm_lead_source, account: account, funnel: other_funnel, stage: other_funnel.stages.first)

      expect(invalid).not_to be_valid
      expect(invalid.errors[:funnel]).to be_present
    end

    it 'accepts inboxes of the account that can hold a lead conversation' do
      inbox = create(:inbox, account: account)
      other_inbox = create(:inbox)

      expect(build(:crm_lead_source, funnel: funnel, account: account, inbox: inbox)).to be_valid
      expect(build(:crm_lead_source, funnel: funnel, account: account, inbox: other_inbox)).not_to be_valid
    end

    it 'refuses inbox channels where a conversation cannot be opened' do
      inbox = create(:channel_telegram, account: account).inbox

      invalid = build(:crm_lead_source, funnel: funnel, account: account, inbox: inbox)

      expect(invalid).not_to be_valid
      expect(invalid.errors[:inbox]).to be_present
    end

    it 'accepts as default assignee only people who can own cards of the funnel' do
      admin = create(:user, account: account, role: :administrator)
      member = create(:user, account: account, role: :agent)
      outsider = create(:user, account: account, role: :agent)
      stranger = create(:user)
      create(:crm_funnel_member, funnel: funnel, user: member)

      expect(build(:crm_lead_source, funnel: funnel, account: account, default_assignee: admin)).to be_valid
      expect(build(:crm_lead_source, funnel: funnel, account: account, default_assignee: member)).to be_valid
      expect(build(:crm_lead_source, funnel: funnel, account: account, default_assignee: outsider)).not_to be_valid
      expect(build(:crm_lead_source, funnel: funnel, account: account, default_assignee: stranger)).not_to be_valid
    end

    it 'keeps labels lower case and accepts only labels of the account' do
      create(:label, account: account, title: 'site')
      create(:label, title: 'outra')

      valid = build(:crm_lead_source, funnel: funnel, account: account, labels: [' Site ', 'site'])
      expect(valid).to be_valid
      expect(valid.labels).to eq(['site'])
      expect(build(:crm_lead_source, funnel: funnel, account: account, labels: ['outra'])).not_to be_valid
    end

    it 'accepts mappings only for the known fields, with a field name each' do
      valid = build(:crm_lead_source, funnel: funnel, account: account,
                                      field_mapping: { 'email' => ' contact.email ', 'phone' => '', 'notes' => 'mensagem' })
      expect(valid).to be_valid
      expect(valid.field_mapping).to eq('email' => 'contact.email', 'notes' => 'mensagem')

      expect(build(:crm_lead_source, funnel: funnel, account: account, field_mapping: { 'cpf' => 'cpf' })).not_to be_valid
      expect(build(:crm_lead_source, funnel: funnel, account: account, field_mapping: { 'email' => 'a b' })).not_to be_valid
      expect(build(:crm_lead_source, funnel: funnel, account: account, field_mapping: { 'email' => { 'x' => 1 } })).not_to be_valid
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

  describe 'when the stage is deleted' do
    it 'keeps the source and falls back to the first open stage' do
      source.stage = funnel.stages.second
      source.save!

      Crm::Funnels::StageRemover.new(stage: funnel.stages.second).perform

      source.reload
      expect(source.stage).to be_nil
      expect(source.target_stage).to eq(funnel.stages.reload.first)
      expect(source).not_to be_valid
    end
  end
end
