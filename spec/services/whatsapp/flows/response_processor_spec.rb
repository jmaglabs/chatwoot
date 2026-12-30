require 'rails_helper'

# Simulated nfm_reply webhooks, with fictitious data.
RSpec.describe Whatsapp::Flows::ResponseProcessor do
  after do
    Redis::Alfred.scan_each(match: 'MESSAGE_SOURCE_KEY::*') { |key| Redis::Alfred.delete(key) }
  end

  let(:channel) { create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false) }
  let(:inbox) { channel.inbox }
  let(:account) { inbox.account }
  let(:flow) { create(:whatsapp_flow, inbox: inbox, flow_id: '501', name: 'Cadastro') }
  let(:answers) { { 'full_name' => 'Maria Teste', 'email' => 'maria@example.test', 'plan' => '1_pro', 'accepts' => true } }

  def webhook(token:, context_id: nil)
    message = {
      from: '5511988887777', id: "wamid.answer-#{SecureRandom.hex(4)}", timestamp: Time.current.to_i.to_s, type: 'interactive',
      interactive: { type: 'nfm_reply', nfm_reply: { name: 'flow', body: 'Sent', response_json: answers.merge('flow_token' => token).to_json } }
    }
    message[:context] = { from: channel.phone_number, id: context_id } if context_id
    { phone_number: channel.phone_number, object: 'whatsapp_business_account',
      entry: [{ changes: [{ value: { contacts: [{ profile: { name: 'Contato' }, wa_id: '5511988887777' }], messages: [message] } }] }] }
      .with_indifferent_access
  end

  def receive(**)
    Whatsapp::IncomingMessageWhatsappCloudService.new(inbox: inbox, params: webhook(**)).perform
    inbox.messages.reorder(:id).last
  end

  it 'ties the answer to the Flow by the token and stores labels and option titles' do
    message = receive(token: WhatsappFlow.build_token(flow.flow_id))

    response = message.content_attributes['whatsapp_flow_response']
    expect(response).to include('whatsapp_flow_id' => flow.id, 'flow_name' => 'Cadastro',
                                'field_labels' => { 'full_name' => 'Nome completo', 'email' => 'E-mail', 'plan' => 'Plano' },
                                'field_options' => { 'plan' => { '0_basic' => 'Básico', '1_pro' => 'Profissional' } })
    expect(response['response_json']).to include('full_name' => 'Maria Teste', 'plan' => '1_pro')
  end

  it 'ties the answer to the Flow through the quoted message (template sent with token "unused")' do
    contact = create(:contact, account: account, phone_number: '+5511988887777')
    contact_inbox = create(:contact_inbox, contact: contact, inbox: inbox, source_id: '5511988887777')
    conversation = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox)
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, source_id: 'wamid.sent-flow',
                     content_attributes: { whatsapp_flow: { whatsapp_flow_id: flow.id, flow_id: '501', via: 'template' } })

    message = receive(token: 'unused', context_id: 'wamid.sent-flow')

    expect(message.content_attributes['whatsapp_flow_response']['whatsapp_flow_id']).to eq(flow.id)
  end

  it 'copies the mapped answers to the contact' do
    create(:custom_attribute_definition, account: account, attribute_model: :contact_attribute, attribute_key: 'plano')
    create(:custom_attribute_definition, account: account, attribute_model: :contact_attribute, attribute_key: 'aceite',
                                         attribute_display_type: :checkbox)
    flow.update!(contact_mapping: { 'full_name' => 'name', 'email' => 'email', 'plan' => 'custom_attribute:plano',
                                    'accepts' => 'custom_attribute:aceite' })

    message = receive(token: WhatsappFlow.build_token(flow.flow_id))

    contact = message.sender.reload
    expect(contact).to have_attributes(name: 'Maria Teste', email: 'maria@example.test', typed_link_at: be_present) # Crm::Ai::PersonProof
    expect(contact.custom_attributes).to include('plano' => 'Profissional', 'aceite' => true)
    expect(message.content_attributes['whatsapp_flow_response']['copied_fields']).to contain_exactly('full_name', 'email', 'plan', 'accepts')
  end

  it 'keeps the labels and the copy to the contact for answers that arrive after the Flow was deleted in Chatwoot' do
    flow.update!(contact_mapping: { 'full_name' => 'name' }, status: 'DEPRECATED', removed_at: Time.current)

    message = receive(token: WhatsappFlow.build_token(flow.flow_id))

    expect(message.content_attributes['whatsapp_flow_response']).to include('whatsapp_flow_id' => flow.id, 'flow_name' => 'Cadastro',
                                                                            'copied_fields' => ['full_name'])
    expect(message.sender.reload.name).to eq('Maria Teste')
  end

  it 'skips an email that belongs to another contact and keeps the message' do
    create(:contact, account: account, email: 'maria@example.test')
    flow.update!(contact_mapping: { 'email' => 'email', 'full_name' => 'name' })

    message = receive(token: WhatsappFlow.build_token(flow.flow_id))

    expect(message.sender.reload.email).to be_nil
    expect(message.content_attributes['whatsapp_flow_response']['copied_fields']).to eq(['full_name'])
  end

  context 'with a phone answer' do
    let(:answers) { { 'full_name' => 'Maria Teste', 'phone' => '(11) 97777-6666' } }

    # Straight to the processor: a contact that came through WhatsApp always has a phone.
    def process_for(contact)
      response = { response_json: answers.merge('flow_token' => WhatsappFlow.build_token(flow.flow_id)) }
      message = Message.new(content_attributes: { whatsapp_flow_response: response }.with_indifferent_access)
      described_class.new(inbox: inbox, message: message, contact: contact).perform
      message.content_attributes['whatsapp_flow_response']
    end

    it 'fills an empty phone in international format' do
      contact = create(:contact, account: account, phone_number: nil)
      flow.update!(contact_mapping: { 'phone' => 'phone' })

      response = process_for(contact)

      expect(contact.reload.phone_number).to eq('+5511977776666')
      expect(response['copied_fields']).to eq(['phone'])
    end

    it 'skips an invalid number or one of another contact' do
      create(:contact, account: account, phone_number: '+5511977776666')
      contact = create(:contact, account: account, phone_number: nil)
      flow.update!(contact_mapping: { 'phone' => 'phone' })

      expect(process_for(contact)).not_to have_key('copied_fields')
      answers['phone'] = '123'
      expect(process_for(contact)).not_to have_key('copied_fields')
      expect(contact.reload.phone_number).to be_nil
    end

    it 'keeps the WhatsApp number the contact already has' do
      flow.update!(contact_mapping: { 'full_name' => 'name', 'phone' => 'phone' })

      message = receive(token: WhatsappFlow.build_token(flow.flow_id))

      expect(message.sender.reload.phone_number).to eq('+5511988887777')
      expect(message.content_attributes['whatsapp_flow_response']['copied_fields']).to eq(['full_name'])
    end
  end

  it 'keeps the plain answer when the Flow is unknown' do
    message = receive(token: 'cwflow.999.abc')

    expect(message.content_attributes['whatsapp_flow_response']).not_to have_key('whatsapp_flow_id')
    expect(message.content).to be_present
  end

  it 'marks the contact as a lead when a rule waits for this Flow' do
    funnel = create(:crm_funnel, :with_stages, account: account)
    rule = create(:crm_lead_rule, account: account, condition_type: 'whatsapp_flow', whatsapp_flow: flow, funnel: funnel)

    message = receive(token: WhatsappFlow.build_token(flow.flow_id))
    Crm::Leads::RuleEngine.new(message.sender).message_received(message)

    expect(CrmLeadMark.find_by(contact_id: message.sender_id)).to have_attributes(rule_id: rule.id)
  end
end
