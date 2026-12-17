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

  describe 'form fields' do
    it 'starts with the six standard fields, name, e-mail and phone always on' do
      source.update!(form_fields: [{ key: 'name', kind: 'standard', enabled: false }, { key: 'title', kind: 'standard', enabled: false }])

      expect(source.form_fields.pluck('key')).to eq(%w[name title email phone value notes])
      expect(source.form_field('name')['enabled']).to be(true)
      expect(source.field_enabled?('title')).to be(false)
      expect(source.require_contact_identity).to be(true)
    end

    it 'keeps field_mapping in sync with the form names, and reads field_mapping from old clients' do
      source.update!(form_fields: [{ key: 'email', kind: 'standard', form_key: 'contato.email' }])
      expect(source.field_mapping).to eq('email' => 'contato.email')
      expect(source.paths_for('email').first).to eq('contato.email')

      source.update!(field_mapping: { 'phone' => 'cel' })
      expect(source.form_field('phone')['form_key']).to eq('cel')
      expect(source.form_field('email')['form_key']).to eq('')
    end

    it 'cannot turn off the name and contact rule once on' do
      source.save!
      source.update!(require_contact_identity: false)

      expect(source.reload.require_contact_identity).to be(true)
    end

    it 'creates the contact attributes of the custom fields, reusing existing ones' do
      create(:custom_attribute_definition, account: account, attribute_model: 'contact_attribute', attribute_key: 'empresa',
                                           attribute_display_name: 'Empresa', attribute_display_type: 'text')

      source.update!(form_fields: [
                       { key: 'empresa', kind: 'custom', label: 'Empresa', type: 'text', enabled: true },
                       { key: 'plano', kind: 'custom', label: 'Plano', type: 'list', options: %w[Mensal Anual], enabled: true }
                     ])

      definitions = CustomAttributeDefinition.where(account_id: account.id, attribute_model: 'contact_attribute')
      expect(definitions.pluck(:attribute_key)).to contain_exactly('empresa', 'plano')
      expect(definitions.find_by(attribute_key: 'plano')).to have_attributes(attribute_display_type: 'list',
                                                                             attribute_values: %w[Mensal Anual])
    end

    it 'explains what is wrong with a custom field' do
      create(:custom_attribute_definition, account: account, attribute_model: 'contact_attribute', attribute_key: 'idade',
                                           attribute_display_name: 'Idade', attribute_display_type: 'number')
      cases = {
        { key: 'empresa', kind: 'custom', label: '', type: 'text' } => 'Give each custom field a name.',
        { key: 'Empresa X', kind: 'custom', label: 'Empresa', type: 'text' } => 'The key of the field "Empresa" must start',
        { key: 'email', kind: 'custom', label: 'E-mail 2', type: 'text' } => 'The key of the field "E-mail 2" is already in use',
        { key: 'cor', kind: 'custom', label: 'Cor', type: 'color' } => 'Choose the type of the field "Cor".',
        { key: 'plano', kind: 'custom', label: 'Plano', type: 'list', options: [] } => 'Enter the list options of the field "Plano".',
        { key: 'idade', kind: 'custom', label: 'Idade', type: 'text' } => 'of another type',
        { key: 'fone2', kind: 'custom', label: 'Fone 2', type: 'text', enabled: true, form_key: 'telefone' } =>
          'Two fields use the form name "telefone"'
      }

      cases.each do |field, message|
        invalid = build(:crm_lead_source, account: account, form_fields: [field])
        expect(invalid).not_to be_valid
        expect(invalid.errors[:form_fields].join).to include(message)
      end
      expect(build(:crm_lead_source, account: account, form_fields: { 'key' => 'name' })).not_to be_valid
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
