require 'rails_helper'

RSpec.describe Crm::LeadSources::Intake do
  let(:account) { create(:account, locale: 'pt_BR') }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:stage) { funnel.stages.second }
  # The examples below use a source from before the form fields: they check
  # that such sources keep working as before. New sources: 'form fields'.
  let(:source) { create(:crm_lead_source, :active, :legacy, account: account, name: 'Site') }
  let!(:rule) do
    create(:crm_lead_rule, account: account, name: 'Leads do site', condition_type: 'lead_source', lead_source: source,
                           funnel: funnel, stage: stage)
  end
  let(:ip) { '203.0.113.9' }

  # Accepts a hash or keywords with string keys: intake('nome' => 'Ana').
  def intake(params = nil, test: false, **fields)
    described_class.new(source, params || fields, remote_ip: ip, test: test).perform
  end

  describe 'a JSON lead' do
    let(:params) do
      { 'name' => 'Maria Souza', 'email' => 'Maria@Example.com', 'phone' => '(11) 98765-4321',
        'message' => 'Quero um orçamento', 'empresa' => 'Acme', 'utm_source' => 'google' }
    end

    it 'creates the contact and the card in the chosen stage' do
      result = intake(params)

      expect(result).to be_ok
      contact = result.contact
      expect(contact).to have_attributes(account_id: account.id, name: 'Maria Souza', email: 'maria@example.com',
                                         phone_number: '+5511987654321', contact_type: 'lead')
      task = result.task
      expect(task).to have_attributes(funnel_id: funnel.id, stage_id: stage.id, contact_id: contact.id,
                                      title: 'Lead: Maria Souza', position: 0, conversation_id: nil)
      expect(task.description).to include('Quero um orçamento', 'empresa: Acme', 'utm_source: google', 'Site')
      expect(task.description).not_to include('Maria@Example.com')
    end

    it 'logs the delivery and bumps the counters' do
      freeze_time do
        result = intake(params)

        event = result.event
        expect(event).to have_attributes(status: 'accepted', error_code: nil, contact_id: result.contact.id,
                                         task_id: result.task.id, account_id: account.id)
        expect(event.remote_ip_hash).to eq(CrmLeadSourceEvent.hash_ip(ip))
        expect(event.remote_ip_hash).not_to include(ip)
        expect(event.payload_excerpt['empresa']).to eq('Acme')
        expect(source.reload).to have_attributes(received_count: 1, last_received_at: Time.current)
      end
    end

    it 'dispatches crm.lead_received with the lead' do
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      result = intake(params)

      expect(Rails.configuration.dispatcher).to have_received(:dispatch).with(
        Events::Types::CRM_LEAD_RECEIVED, anything,
        hash_including(lead_source: source, task: result.task, contact: result.contact, conversation: nil, account: account)
      )
    end

    it 'asks the funnel event routes to place the card when they exist' do
      router = class_double(Class.new { def self.call(**); end })
      allow(router).to receive(:call)
      stub_const('Crm::Funnels::EventRouter', router)

      result = intake(params)

      expect(router).to have_received(:call).with(event: 'lead_received', task: result.task)
    end
  end

  describe 'a form post' do
    it 'reads the Portuguese keys sent by HTML forms' do
      params = ActionController::Parameters.new(
        'nome' => 'João', 'e-mail' => 'joao@example.com', 'whatsapp' => '+55 21 99876-5432', 'mensagem' => 'Olá'
      )

      result = intake(params)

      expect(result.contact).to have_attributes(name: 'João', email: 'joao@example.com', phone_number: '+5521998765432')
      expect(result.task.description).to start_with('Olá')
    end

    it 'ignores files sent in multipart forms' do
      file = Rack::Test::UploadedFile.new(StringIO.new('conteúdo'), 'text/plain', original_filename: 'cv.txt')

      result = intake('nome' => 'Ana', 'anexo' => file)

      expect(result).to be_ok
      expect(result.event.payload_excerpt.keys).to eq(['nome'])
    end
  end

  describe 'field mapping' do
    it 'follows the mapped paths, nested ones included' do
      source.update!(field_mapping: { 'name' => 'lead.full', 'email' => 'contact.email', 'title' => 'assunto_x',
                                      'value' => 'orcamento', 'notes' => 'obs' })

      result = intake('lead' => { 'full' => 'Carla Dias' }, 'contact' => { 'email' => 'carla@example.com' },
                      'assunto_x' => 'Plano anual', 'orcamento' => '1500', 'obs' => 'Ligar à tarde')

      expect(result.contact).to have_attributes(name: 'Carla Dias', email: 'carla@example.com')
      expect(result.task.title).to eq('Plano anual')
      expect(result.task.description).to include('Ligar à tarde', 'Valor: 1500')
    end

    it 'falls back to the common keys when the mapped key is empty' do
      source.update!(field_mapping: { 'email' => 'mail_principal' })

      result = intake('email' => 'pedro@example.com')

      expect(result.contact.email).to eq('pedro@example.com')
      expect(result.contact.name).to eq('pedro')
      expect(result.task.title).to eq('Lead: pedro@example.com')
    end
  end

  describe 'contact matching' do
    it 'finds the contact by e-mail without case and fills the missing phone' do
      contact = create(:contact, account: account, name: 'Maria', email: 'maria@example.com', phone_number: nil)

      result = intake('nome' => 'Outro nome', 'email' => 'MARIA@example.com', 'telefone' => '11987654321')

      expect(result.contact).to eq(contact)
      expect(contact.reload).to have_attributes(name: 'Maria', phone_number: '+5511987654321')
      expect(Contact.where(account_id: account.id).count).to eq(1)
    end

    it 'finds the contact by phone when the e-mail is new' do
      contact = create(:contact, account: account, email: 'velho@example.com', phone_number: '+5511987654321')

      result = intake('email' => 'novo@example.com', 'phone' => '+55 (11) 98765-4321')

      expect(result.contact).to eq(contact)
      expect(contact.reload.email).to eq('velho@example.com')
    end

    it 'never matches contacts of another account' do
      other_contact = create(:contact, email: 'maria@example.com', phone_number: '+5511987654321')

      result = intake('email' => 'maria@example.com', 'phone' => '11987654321')

      expect(result.contact).not_to eq(other_contact)
      expect(result.contact.account_id).to eq(account.id)
      expect(other_contact.reload.account_id).not_to eq(account.id)
    end

    it 'keeps phones it cannot read on the card instead of the contact' do
      result = intake('nome' => 'Bia', 'telefone' => '123')

      expect(result.contact.phone_number).to be_nil
      expect(result.task.description).to include('Telefone enviado (não reconhecido): 123')
    end
  end

  describe 'with an inbox' do
    let(:inbox) { create(:channel_api, account: account).inbox }

    before { rule.update!(target_inbox: inbox) }

    it 'opens a conversation for the contact without sending any message' do
      result = intake('nome' => 'Rita', 'email' => 'rita@example.com')

      conversation = result.conversation
      expect(conversation).to have_attributes(inbox_id: inbox.id, contact_id: result.contact.id, account_id: account.id)
      expect(result.task.conversation).to eq(conversation)
      expect(conversation.messages.outgoing).to be_empty
    end

    it 'still creates the card when the inbox cannot hold the conversation' do
      whatsapp_inbox = create(:channel_whatsapp, account: account, sync_templates: false, validate_provider_config: false).inbox
      rule.update!(target_inbox: whatsapp_inbox)

      result = intake('nome' => 'Sem telefone', 'email' => 'semfone@example.com')

      expect(result).to be_ok
      expect(result.conversation).to be_nil
      expect(result.task.contact).to eq(result.contact)
      expect(result.event.error_code).to eq('conversation_not_created')
    end
  end

  describe 'labels' do
    let(:inbox) { create(:channel_api, account: account).inbox }

    before do
      create(:label, account: account, title: 'site')
      create(:label, account: account, title: 'orcamento')
      rule.update!(target_inbox: inbox)
      source.update!(labels: %w[site orcamento])
    end

    it 'labels the conversation and the contact' do
      result = intake('nome' => 'Lia', 'email' => 'lia@example.com')

      expect(result.conversation.reload.label_list).to contain_exactly('site', 'orcamento')
      expect(result.contact.reload.label_list).to contain_exactly('site', 'orcamento')
    end
  end

  describe 'assignee' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let(:member) { create(:user, account: account, role: :agent) }

    before { create(:crm_funnel_member, funnel: funnel, user: member) }

    it 'uses the assignee of the rule' do
      rule.update!(assignee: admin)

      expect(intake('nome' => 'Lia').task.assignee).to eq(admin)
    end

    it 'uses the funnel round robin when the funnel assigns cards' do
      funnel.update!(auto_assign_task: true)

      expect(intake('nome' => 'Lia').task.assignee).to eq(member)
    end

    it 'leaves the card without assignee otherwise' do
      expect(intake('nome' => 'Lia').task.assignee).to be_nil
    end
  end

  describe 'rejected deliveries' do
    it 'refuses a lead without name, e-mail or phone' do
      allow(Rails.configuration.dispatcher).to receive(:dispatch)

      result = nil
      expect { result = intake('mensagem' => 'Oi', 'email' => 'invalido') }.not_to change(CrmTask, :count)

      expect(result).not_to be_ok
      expect(result.error_code).to eq('missing_contact_data')
      expect(result.event).to have_attributes(status: 'rejected', error_code: 'missing_contact_data', task_id: nil)
      expect(source.reload.received_count).to eq(0)
      expect(Contact.where(account_id: account.id)).to be_empty
      expect(Rails.configuration.dispatcher).not_to have_received(:dispatch).with(Events::Types::CRM_LEAD_RECEIVED, any_args)
    end

    it 'falls back to the first open stage when the chosen stage was deleted' do
      rule.update_columns(stage_id: nil) # rubocop:disable Rails/SkipsModelValidations

      expect(intake('nome' => 'Ana').task.stage).to eq(funnel.stages.first)
    end
  end

  describe 'lead rules' do
    let(:other_funnel) { create(:crm_funnel, :with_stages, account: account) }

    it 'receives the lead without a card when no rule acts on the source' do
      rule.destroy!

      result = nil
      expect { result = intake('nome' => 'Ana', 'email' => 'ana@example.com') }.not_to change(CrmTask, :count)

      expect(result).to be_ok
      expect(result.contact).to have_attributes(name: 'Ana', contact_type: 'lead')
      expect(result.task).to be_nil
      expect(result.event).to have_attributes(status: 'accepted', error_code: 'no_rule', task_id: nil)
      expect(source.reload.received_count).to eq(1)
    end

    it 'ignores rules that are off or belong to another source' do
      rule.update!(active: false)
      create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: create(:crm_lead_source, account: account),
                             funnel: other_funnel)

      expect { intake('nome' => 'Ana') }.not_to change(CrmTask, :count)
    end

    it 'uses the rules for any source' do
      rule.destroy!
      create(:crm_lead_rule, account: account, condition_type: 'lead_source', any_lead_source: true, funnel: other_funnel)

      expect(intake('nome' => 'Ana').task).to have_attributes(funnel_id: other_funnel.id, stage_id: other_funnel.first_open_stage.id)
    end

    it 'makes one card per funnel, with the stage of the rule of this source first' do
      create(:crm_lead_rule, account: account, condition_type: 'lead_source', any_lead_source: true, funnel: funnel,
                             stage: funnel.stages.first)
      create(:crm_lead_rule, account: account, condition_type: 'lead_source', lead_source: source, funnel: other_funnel)

      result = nil
      expect { result = intake('nome' => 'Ana') }.to change(CrmTask, :count).by(2)

      expect(result.tasks.map { |task| [task.funnel_id, task.stage_id] })
        .to contain_exactly([funnel.id, stage.id], [other_funnel.id, other_funnel.first_open_stage.id])
      expect(result.task.funnel_id).to eq(funnel.id)
    end

    it 'only marks the contact when the rule has no funnel' do
      rule.update!(funnel: nil)

      result = nil
      expect { result = intake('nome' => 'Ana') }.not_to change(CrmTask, :count)

      expect(result.event.error_code).to be_nil
    end
  end

  describe 'form fields' do
    let(:custom_fields) do
      [
        { key: 'empresa', kind: 'custom', label: 'Empresa', type: 'text', enabled: true, required: true },
        { key: 'funcionarios', kind: 'custom', label: 'Funcionários', type: 'number', enabled: true },
        { key: 'data_evento', kind: 'custom', label: 'Data do evento', type: 'date', enabled: true, form_key: 'quando' },
        { key: 'plano', kind: 'custom', label: 'Plano', type: 'list', options: %w[Mensal Anual], enabled: true },
        { key: 'aceite', kind: 'custom', label: 'Aceite', type: 'checkbox', enabled: true }
      ]
    end
    let(:source) { create(:crm_lead_source, :active, account: account, name: 'Site', form_fields: custom_fields) }

    it 'asks a new source for a name and an e-mail or a phone' do
      no_name = intake('email' => 'ana@example.com', 'empresa' => 'Acme')
      no_contact = intake('nome' => 'Ana', 'email' => 'invalido', 'empresa' => 'Acme')

      expect(no_name).to have_attributes(error_code: 'missing_required_fields', error_fields: ['nome'],
                                         error_message: 'Faltam campos obrigatórios: nome.')
      expect(no_contact.error_fields).to eq(['email ou telefone'])
      expect(Contact.where(account_id: account.id)).to be_empty
    end

    it 'refuses a lead without a required field and names it by its form name' do
      fields = source.form_fields.map { |field| field['key'] == 'title' ? field.merge('required' => true, 'form_key' => 'assunto') : field }
      source.update!(form_fields: fields)

      result = intake('nome' => 'Ana', 'email' => 'ana@example.com')

      expect(result).not_to be_ok
      expect(result.error_fields).to eq(%w[assunto empresa])
      expect(result.event).to have_attributes(status: 'rejected', error_code: 'missing_required_fields', error_fields: %w[assunto empresa])
      expect(source.reload.received_count).to eq(0)
    end

    it 'saves the custom fields on the contact, with their types, and lists them on the card' do
      result = intake('nome' => 'Ana', 'email' => 'ana@example.com', 'empresa' => 'Acme', 'funcionarios' => '1.500',
                      'quando' => '31/12/2026', 'plano' => 'anual', 'aceite' => 'on')

      expect(result).to be_ok
      expect(result.contact.reload.custom_attributes).to eq(
        'empresa' => 'Acme', 'funcionarios' => 1500, 'data_evento' => '2026-12-31', 'plano' => 'Anual', 'aceite' => true
      )
      expect(result.task.description).to include('Empresa: Acme', 'Funcionários: 1500', 'Data do evento: 2026-12-31',
                                                  'Plano: Anual', 'Aceite: Sim')
      expect(result.task.description).not_to include('Outros campos')
      expect(CustomAttributeDefinition.where(account_id: account.id, attribute_model: 'contact_attribute').pluck(:attribute_key))
        .to contain_exactly('empresa', 'funcionarios', 'data_evento', 'plano', 'aceite')
    end

    it 'refuses values that do not fit the field type' do
      result = intake('nome' => 'Ana', 'email' => 'ana@example.com', 'empresa' => 'Acme', 'funcionarios' => 'muitos',
                      'quando' => '31/02/2026', 'plano' => 'Semanal')

      expect(result).to have_attributes(error_code: 'invalid_fields', error_fields: %w[funcionarios quando plano])
      expect(result.error_message).to eq('Confira o valor destes campos: funcionarios, quando, plano.')
    end

    it 'needs a required checkbox to be checked' do
      fields = source.form_fields.map { |field| field['key'] == 'aceite' ? field.merge('required' => true) : field }
      source.update!(form_fields: fields)

      result = intake('nome' => 'Ana', 'email' => 'ana@example.com', 'empresa' => 'Acme', 'aceite' => 'false')

      expect(result.error_fields).to eq(['aceite'])
    end

    it 'never overwrites a custom attribute the contact already has' do
      contact = create(:contact, account: account, email: 'ana@example.com', custom_attributes: { 'empresa' => 'Antiga' })

      intake('nome' => 'Ana', 'email' => 'ana@example.com', 'empresa' => 'Nova', 'plano' => 'Mensal')

      expect(contact.reload.custom_attributes).to eq('empresa' => 'Antiga', 'plano' => 'Mensal')
    end

    it 'sends the fields turned off to the other fields of the card' do
      fields = source.form_fields.map { |field| field['key'] == 'notes' ? field.merge('enabled' => false) : field }
      source.update!(form_fields: fields)

      result = intake('nome' => 'Ana', 'email' => 'ana@example.com', 'empresa' => 'Acme', 'mensagem' => 'Oi')

      expect(result.task.description).to include("Outros campos:\nmensagem: Oi")
    end

    it 'checks only the name and contact of the test lead' do
      result = intake({}, test: true)

      expect(result).to be_ok
      expect(result.contact.custom_attributes).to eq({})
    end
  end

  describe 'test mode' do
    it 'keeps the test card isolated from conversation and label automations' do
      create(:label, account: account, title: 'website')
      rule.update!(target_inbox: create(:channel_api, account: account).inbox)
      source.update!(labels: ['website'])
      result = intake({}, test: true)

      expect(result.task.reload.conversation).to be_nil
      expect(result.contact.reload.label_list).to be_empty
      expect(result.event.status).to eq('test')
    end

    it 'creates the test lead with the test status, even when the source is off' do
      source.update!(active: false)

      result = intake({}, test: true)

      expect(result).to be_ok
      expect(result.task.title).to eq('Lead de teste')
      expect(result.contact.name).to eq('Lead de teste')
      expect(result.event.status).to eq('test')
      expect(source.reload.received_count).to eq(0)
    end

    it 'reuses the same test contact' do
      first = intake({}, test: true)
      second = intake({}, test: true)

      expect(second.contact).to eq(first.contact)
    end
  end
end
