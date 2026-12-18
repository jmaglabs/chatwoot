require 'rails_helper'

RSpec.describe Whatsapp::Flows::SendService do
  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:inbox) { channel.inbox }
  let(:account) { inbox.account }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:contact) { create(:contact, account: account, phone_number: '+5511999990000') }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: '5511999990000') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:flow) { create(:whatsapp_flow, inbox: inbox, flow_id: '501', name: 'Cadastro') }
  let(:params) do
    { whatsapp_flow_id: flow.id, header: 'Cadastro rápido', body: 'Preencha seus dados', footer: 'Leva 1 minuto',
      cta: 'Abrir cadastro', screen: 'WELCOME', data: { 'plano' => 'pro' } }
  end

  def service(overrides = {})
    described_class.new(conversation: conversation, user: agent, params: params.merge(overrides))
  end

  before do
    create(:message, account: account, inbox: inbox, conversation: conversation, sender: contact, message_type: :incoming, content: 'Oi')
  end

  it 'creates an outgoing message with the Flow details' do
    message = service.perform

    details = message.content_attributes['whatsapp_flow']
    expect(message).to have_attributes(content: 'Preencha seus dados', message_type: 'outgoing', sender: agent)
    expect(details).to include('whatsapp_flow_id' => flow.id, 'flow_id' => '501', 'name' => 'Cadastro', 'cta' => 'Abrir cadastro',
                               'screen' => 'WELCOME', 'data' => { 'plano' => 'pro' }, 'via' => 'interactive')
    expect(details['flow_token']).to start_with('cwflow.501.')
  end

  it 'sends it to Meta as an interactive flow message' do
    message = service.perform
    request = stub_request(:post, %r{graph.facebook.com/v\d+\.\d+/123456789/messages})
              .to_return(status: 200, headers: { 'Content-Type' => 'application/json' }, body: { messages: [{ id: 'wamid.flow1' }] }.to_json)

    expect(channel.send_message('5511999990000', message)).to eq('wamid.flow1')

    expect(request.with do |req|
      body = JSON.parse(req.body)
      parameters = body.dig('interactive', 'action', 'parameters')
      body['type'] == 'interactive' && body['to'] == '5511999990000' &&
        body['interactive'].slice('type', 'header', 'body', 'footer') == {
          'type' => 'flow', 'header' => { 'type' => 'text', 'text' => 'Cadastro rápido' },
          'body' => { 'text' => 'Preencha seus dados' }, 'footer' => { 'text' => 'Leva 1 minuto' }
        } &&
        parameters == { 'flow_message_version' => '3', 'flow_token' => message.content_attributes['whatsapp_flow']['flow_token'],
                        'flow_id' => '501', 'flow_cta' => 'Abrir cadastro', 'flow_action' => 'navigate',
                        'flow_action_payload' => { 'screen' => 'WELCOME', 'data' => { 'plano' => 'pro' } } }
    end).to have_been_made
  end

  it 'fails the message when the Flow was unpublished before sending' do
    message = service.perform
    flow.update!(status: 'DEPRECATED')

    expect(channel.send_message('5511999990000', message)).to be_nil
    expect(message.reload).to have_attributes(status: 'failed')
  end

  it 'never sends a Flow deleted in Chatwoot, even if a late sync says it is published' do
    message = service.perform
    flow.update!(removed_at: Time.current)

    expect { service.perform }.to raise_error(described_class::Error, I18n.t('whatsapp_flows.errors.flow_not_found'))
    expect(channel.send_message('5511999990000', message)).to be_nil
    expect(message.reload).to have_attributes(status: 'failed')
  end

  it 'refuses outside the 24 hour window' do
    Message.where(conversation: conversation).update_all(created_at: 2.days.ago) # rubocop:disable Rails/SkipsModelValidations

    expect { service.perform }.to raise_error(described_class::Error, /janela de 24 horas|24-hour window/)
  end

  it 'refuses drafts, other inboxes, missing texts and unknown screens' do
    draft = create(:whatsapp_flow, inbox: inbox, status: 'DRAFT')
    other = create(:whatsapp_flow)

    expect { service(whatsapp_flow_id: draft.id).perform }.to raise_error(described_class::Error)
    expect { service(whatsapp_flow_id: other.id).perform }.to raise_error(described_class::Error)
    expect { service(body: ' ').perform }.to raise_error(described_class::Error)
    expect { service(cta: 'x' * 31).perform }.to raise_error(described_class::Error)
    expect { service(screen: 'NOPE').perform }.to raise_error(described_class::Error)
    expect { service(screen: '').perform }.to raise_error(described_class::Error)
    expect { service(data: 'texto').perform }.to raise_error(described_class::Error)
  end

  it 'refuses inboxes that are not WhatsApp Cloud API' do
    api_conversation = create(:conversation, account: account)

    expect do
      described_class.new(conversation: api_conversation, user: agent, params: params).perform
    end.to raise_error(described_class::Error)
  end
end
