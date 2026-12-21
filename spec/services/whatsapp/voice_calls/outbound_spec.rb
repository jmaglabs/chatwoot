require 'rails_helper'

describe Whatsapp::VoiceCalls::Outbound do
  subject(:outbound) { described_class.new(conversation: conversation, user: agent) }

  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:channel) do
    create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false).tap do |ch|
      ch.update!(provider_config: ch.provider_config.merge('receive_voice_calls' => true, 'make_voice_calls' => true))
    end
  end
  let(:inbox) { channel.inbox }
  let(:contact) { create(:contact, account: account, name: 'Maria Cliente') }
  let(:contact_inbox) { create(:contact_inbox, contact: contact, inbox: inbox, source_id: '5511999990000') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox) }
  let(:phone_id) { channel.provider_config['phone_number_id'] }
  let(:calls_url) { "https://graph.facebook.com/v23.0/#{phone_id}/calls" }
  let(:permissions_url) { "https://graph.facebook.com/v23.0/#{phone_id}/call_permissions" }
  let(:settings_url) { "https://graph.facebook.com/v23.0/#{phone_id}/settings" }
  let(:sdp_offer) { "v=0\r\no=- 1 2 IN IP4 127.0.0.1\r\n" }

  def stub_permissions(status: 'temporary', can_call: true, can_request: true)
    stub_request(:get, permissions_url).with(query: { 'user_wa_id' => '5511999990000' }).to_return(
      status: 200, headers: { 'Content-Type' => 'application/json' },
      body: {
        messaging_product: 'whatsapp',
        permission: { status: status, expiration_time: 1_767_225_600 },
        actions: [
          { action_name: 'start_call', can_perform_action: can_call,
            limits: [{ time_period: 'PT24H', max_allowed: 100, current_usage: 1 }] },
          { action_name: 'send_call_permission_request', can_perform_action: can_request,
            limits: [{ time_period: 'PT24H', max_allowed: 1, current_usage: 0 }] }
        ]
      }.to_json
    )
  end

  # Settings of the number, read again once when Meta refuses something.
  def stub_sip(status)
    calling = { status: 'ENABLED', sip: { status: status, servers: [{ hostname: 'sip.example.com' }] } }
    stub_request(:get, settings_url).to_return(status: 200, body: { calling: calling }.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def open_messaging_window
    create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, sender: contact)
  end

  before do
    create(:inbox_member, inbox: inbox, user: agent)
    stub_sip('DISABLED')
  end

  describe '#blocked_reason' do
    it 'is nil when the agent can call' do
      expect(outbound.blocked_reason).to be_nil
    end

    it 'requires the outbound switch of the inbox' do
      channel.update!(provider_config: channel.provider_config.merge('make_voice_calls' => false))
      expect(described_class.new(conversation: conversation.reload, user: agent).blocked_reason).to eq('disabled')
    end

    it 'requires receiving calls too' do
      channel.update!(provider_config: channel.provider_config.merge('receive_voice_calls' => false))
      expect(described_class.new(conversation: conversation.reload, user: agent).blocked_reason).to eq('disabled')
    end

    it 'only lets inbox members call' do
      outsider = create(:user, account: account, role: :agent)
      expect(described_class.new(conversation: conversation, user: outsider).blocked_reason).to eq('not_inbox_member')
    end

    it 'checks membership before the inbox switches' do
      channel.update!(provider_config: channel.provider_config.merge('make_voice_calls' => false))
      outsider = create(:user, account: account, role: :agent)
      expect(described_class.new(conversation: conversation.reload, user: outsider).blocked_reason).to eq('not_inbox_member')
    end

    it 'respects the emergency pause of the account' do
      CrmSendSetting.create!(account: account, paused: true, paused_at: Time.current)
      expect(outbound.blocked_reason).to eq('account_paused')
    end

    it 'respects the sending hours of the inbox' do
      create(:crm_send_guard, inbox: inbox, window_start: '09:00', window_end: '18:00', timezone: 'UTC')
      travel_to(Time.utc(2026, 12, 16, 22, 0)) do
        expect(described_class.new(conversation: conversation.reload, user: agent).blocked_reason).to eq('outside_hours')
      end
      travel_to(Time.utc(2026, 12, 16, 12, 0)) do
        expect(described_class.new(conversation: conversation.reload, user: agent).blocked_reason).to be_nil
      end
    end

    it 'blocks blocked contacts' do
      contact.update!(blocked: true)
      expect(outbound.blocked_reason).to eq('contact_blocked')
    end

    it 'blocks who is in the blacklist' do
      ContactBlacklist.add!(contact)
      expect(outbound.blocked_reason).to eq('contact_blacklisted')
    end

    it 'only works on WhatsApp Cloud inboxes' do
      api_inbox = create(:inbox, account: account)
      create(:inbox_member, inbox: api_inbox, user: agent)
      other = create(:conversation, account: account, inbox: api_inbox, contact: contact)
      expect(described_class.new(conversation: other, user: agent).blocked_reason).to eq('not_whatsapp_cloud')
    end
  end

  describe '#status' do
    it 'reads the permission and limits from Meta' do
      stub_permissions
      status = outbound.status

      expect(status[:permission]).to include(status: 'temporary', expires_at: 1_767_225_600, source: 'meta')
      expect(status[:can_start_call]).to be(true)
      expect(status[:can_request_permission]).to be(true)
      expect(status[:limits]['start_call'].first['max_allowed']).to eq(100)
      expect(status[:messaging_window_open]).to be(false)
    end

    it 'says whether the call will be recorded and transcribed, without the other settings' do
      stub_permissions
      expect(outbound.status[:capture]).to eq(record: false, transcribe: false)

      channel.update!(provider_config: channel.provider_config.merge('record_voice_calls' => true, 'voice_call_capture_purpose' => 'qualidade'))
      status = described_class.new(conversation: conversation.reload, user: agent).status
      expect(status[:capture]).to eq(record: true, transcribe: false)
    end

    it 'does not tell the inbox choices to agents outside the inbox' do
      outsider = create(:user, account: account, role: :agent)
      expect(described_class.new(conversation: conversation, user: outsider).status).not_to include(:capture)
    end

    it 'does not call Meta when blocked' do
      CrmSendSetting.create!(account: account, paused: true, paused_at: Time.current)
      expect(outbound.status).to include(blocked_reason: 'account_paused', can_start_call: false, permission: nil)
      expect(a_request(:get, /call_permissions/)).not_to have_been_made
    end

    it 'reports Meta errors without raising' do
      stub_request(:get, permissions_url).with(query: hash_including({}))
                                         .to_return(status: 400, body: { error: { message: 'Calling not enabled', code: 138_000 } }.to_json,
                                                    headers: { 'Content-Type' => 'application/json' })
      expect(outbound.status).to include(can_start_call: false, meta_error_code: 138_000)

      settings_stub = stub_sip('ENABLED')
      status = described_class.new(conversation: conversation, user: agent).status
      expect(status).to include(blocked_reason: 'sip_active', can_start_call: false)
      expect(status).not_to include(:meta_error)
      expect(settings_stub).to have_been_requested.twice # once per refused read
    end

    it 'shows the last permission request of the contact' do
      stub_permissions(status: 'no_permission', can_call: false)
      open_messaging_window
      message = outbound.request_permission!('')

      status = described_class.new(conversation: conversation, user: agent).status
      expect(status[:request]).to include(message_id: message.id, state: 'pending')
    end
  end

  describe 'call permission templates' do
    let(:permission_template) do
      { 'name' => 'pedido_ligacao', 'language' => 'pt_BR', 'status' => 'APPROVED', 'category' => 'UTILITY',
        'components' => [{ 'type' => 'BODY', 'text' => 'Oi {{1}}, podemos ligar pelo WhatsApp?' }, { 'type' => 'CALL_PERMISSION_REQUEST' }] }
    end
    let(:plain_template) do
      { 'name' => 'aviso', 'language' => 'pt_BR', 'status' => 'APPROVED', 'category' => 'UTILITY',
        'components' => [{ 'type' => 'BODY', 'text' => 'Aviso' }] }
    end

    before do
      channel.update!(message_templates: [permission_template, plain_template,
                                          permission_template.merge('name' => 'pendente', 'status' => 'PENDING'),
                                          permission_template.merge('name' => 'com_imagem', 'components' => [
                                                                      { 'type' => 'HEADER', 'format' => 'IMAGE' },
                                                                      { 'type' => 'call_permission_request' }
                                                                    ])])
    end

    it 'lists only approved templates with the call permission button that the panel can send' do
      stub_permissions(status: 'no_permission', can_call: false)
      expect(outbound.status[:templates]).to eq(
        [{ name: 'pedido_ligacao', language: 'pt_BR', category: 'utility', body: 'Oi {{1}}, podemos ligar pelo WhatsApp?', variables: ['1'] }]
      )
    end

    it 'sends the permission request as a template outside the 24 hour window' do
      message = outbound.request_permission!(nil, template: { name: 'pedido_ligacao', language: 'pt_BR' }, variables: { '1' => 'Maria' })

      expect(message.content).to eq('Oi Maria, podemos ligar pelo WhatsApp?')
      expect(message.additional_attributes['template_params']).to eq(
        'name' => 'pedido_ligacao', 'language' => 'pt_BR', 'category' => 'utility', 'processed_params' => { 'body' => { '1' => 'Maria' } }
      )
      expect(message.content_attributes['whatsapp_call_permission'])
        .to eq('type' => 'request', 'state' => 'pending', 'delivery' => 'template', 'template_name' => 'pedido_ligacao')
    end

    it 'refuses unknown templates and empty variables' do
      expect { outbound.request_permission!(nil, template: { name: 'aviso', language: 'pt_BR' }) }
        .to raise_error(described_class::Blocked, 'template_not_found')
      expect { outbound.request_permission!(nil, template: { name: 'pedido_ligacao', language: 'pt_BR' }, variables: { '1' => ' ' }) }
        .to raise_error(described_class::Blocked, 'template_variables_missing')
      expect(Message.count).to eq(0)
    end

    it 'shows why the last request was not delivered' do
      stub_permissions(status: 'no_permission', can_call: false)
      message = outbound.request_permission!(nil, template: { name: 'pedido_ligacao', language: 'pt_BR' }, variables: { '1' => 'Maria' })
      message.update!(status: :failed, external_error: 'Limite de pedidos')

      request = described_class.new(conversation: conversation, user: agent).status[:request]
      expect(request).to include(state: 'failed', delivery: 'template', error: 'Limite de pedidos')
    end
  end

  describe '#request_permission!' do
    it 'creates the permission request message with the default text' do
      open_messaging_window
      message = outbound.request_permission!(nil)

      expect(message).to be_outgoing
      expect(message.sender).to eq(agent)
      expect(message.content).to include('WhatsApp')
      expect(message.content_attributes['whatsapp_call_permission']).to eq('type' => 'request', 'state' => 'pending')
    end

    it 'needs the 24h messaging window' do
      expect { outbound.request_permission!('Posso ligar?') }.to raise_error(described_class::Blocked, 'outside_messaging_window')
    end
  end

  describe '#dial!' do
    it 'sends the SDP offer to Meta and stores the outbound call' do
      stub = stub_request(:post, calls_url)
             .with(body: hash_including('messaging_product' => 'whatsapp', 'to' => '5511999990000', 'action' => 'connect',
                                        'session' => { 'sdp_type' => 'offer', 'sdp' => sdp_offer }))
             .to_return(status: 200, body: { messaging_product: 'whatsapp', calls: [{ id: 'wacid.OUT' }] }.to_json,
                        headers: { 'Content-Type' => 'application/json' })

      call = nil
      expect { call = outbound.dial!(sdp_offer) }.to have_enqueued_job(Whatsapp::VoiceCalls::RingTimeoutJob)

      expect(stub).to have_been_made
      expect(call).to be_outbound
      expect(call).to be_dialing
      expect(call.provider_call_id).to eq('wacid.OUT')
      expect(call.agent).to eq(agent)
      expect(a_request(:post, calls_url).with(body: hash_including('biz_opaque_callback_data' => "chatwoot-call-#{call.id}")))
        .to have_been_made
    end

    it 'keeps in the call what was asked for at that moment' do
      channel.provider_config.merge!('record_voice_calls' => true, 'transcribe_voice_calls' => true)
      channel.save!(validate: false)
      stub_request(:post, calls_url).to_return(status: 200, body: { calls: [{ id: 'wacid.OUT' }] }.to_json,
                                               headers: { 'Content-Type' => 'application/json' })

      expect(outbound.dial!(sdp_offer).reload.captures_requested).to eq(%w[recording transcript])
    end

    it 'removes the call when Meta refuses it' do
      stub_request(:post, calls_url).to_return(
        status: 400, headers: { 'Content-Type' => 'application/json' },
        body: { error: { message: 'No approved call permission', code: 138_006 } }.to_json
      )

      expect { outbound.dial!(sdp_offer) }.to raise_error(Whatsapp::VoiceCalls::ApiClient::Error) { |e| expect(e.code).to eq(138_006) }
      expect(WhatsappVoiceCall.count).to eq(0)
    end

    it 'explains a refused call when the number is tied to another calling system (SIP)' do
      stub_request(:post, calls_url).to_return(status: 400, headers: { 'Content-Type' => 'application/json' },
                                               body: { error: { message: 'Refused', code: 100 } }.to_json)
      settings_stub = stub_sip('ENABLED')

      expect { outbound.dial!(sdp_offer) }.to raise_error(described_class::Blocked, 'sip_active')
      expect(settings_stub).to have_been_requested.once
      expect(WhatsappVoiceCall.count).to eq(0)
    end

    it 'keeps the Meta error when the settings cannot be read' do
      stub_request(:post, calls_url).to_return(status: 400, headers: { 'Content-Type' => 'application/json' },
                                               body: { error: { message: 'Refused', code: 100 } }.to_json)
      stub_request(:get, settings_url).to_timeout

      expect { outbound.dial!(sdp_offer) }.to raise_error(Whatsapp::VoiceCalls::ApiClient::Error, 'Refused')
    end

    it 'refuses a second live call to the same contact' do
      WhatsappVoiceCall.create!(account: account, inbox: inbox, contact: contact, conversation: conversation,
                                provider_call_id: 'wacid.LIVE', status: 'in_progress')
      expect { outbound.dial!(sdp_offer) }.to raise_error(described_class::Blocked, 'call_in_progress')
    end

    it 'refuses an invalid offer' do
      expect { outbound.dial!('nope') }.to raise_error(described_class::Blocked, 'invalid_offer')
    end
  end
end
