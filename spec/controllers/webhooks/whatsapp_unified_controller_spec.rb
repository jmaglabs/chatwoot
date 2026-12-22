require 'rails_helper'

RSpec.describe 'Webhooks::WhatsappUnifiedController', type: :request do
  let(:secret_a) { 'app-secret-account-a' }
  let(:secret_b) { 'app-secret-account-b' }
  let(:channel_a) { cloud_channel(phone_number: '+5521000000001', phone_number_id: '1001', app_secret: secret_a) }
  let(:channel_b) { cloud_channel(phone_number: '+5511000000002', phone_number_id: '2002', app_secret: secret_b) }

  def cloud_channel(phone_number:, phone_number_id:, app_secret: nil)
    channel = create(:channel_whatsapp, provider: 'whatsapp_cloud', phone_number: phone_number,
                                        sync_templates: false, validate_provider_config: false)
    # An inbox token left by an older version: it must not open the single URL.
    config = channel.provider_config.merge('phone_number_id' => phone_number_id, 'webhook_verify_token' => "fake-old-inbox-token-#{phone_number_id}")
    config['app_secret'] = app_secret if app_secret
    channel.update_column(:provider_config, config) # rubocop:disable Rails/SkipsModelValidations
    channel.reload
  end

  def change_for(channel, field: 'messages', value: {})
    {
      field: field,
      value: value.merge(metadata: { display_phone_number: channel.phone_number.delete_prefix('+'),
                                     phone_number_id: channel.provider_config['phone_number_id'] })
    }
  end

  def payload_with(*entries)
    { object: 'whatsapp_business_account', entry: entries }
  end

  def signature_for(body, secret)
    "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', secret, body)}"
  end

  def post_unified(body, signature: nil)
    headers = { 'CONTENT_TYPE' => 'application/json' }
    headers['X-Hub-Signature-256'] = signature if signature
    post '/webhooks/whatsapp', params: body, headers: headers
  end

  before do
    InstallationConfig.where(name: 'WHATSAPP_APP_SECRET').delete_all
    GlobalConfig.clear_cache
    allow(Webhooks::WhatsappEventsJob).to receive(:perform_later)
  end

  describe 'GET /webhooks/whatsapp' do
    let(:global_token) { 'fake-global-verify-token-0001' }

    def verify_with(token)
      params = { 'hub.mode' => 'subscribe', 'hub.challenge' => '4242' }
      params['hub.verify_token'] = token if token
      get '/webhooks/whatsapp', params: params
    end

    context 'with the verify token set in Super Admin' do
      before do
        InstallationConfig.where(name: 'WHATSAPP_WEBHOOK_VERIFY_TOKEN').delete_all
        create(:installation_config, name: 'WHATSAPP_WEBHOOK_VERIFY_TOKEN', value: global_token, locked: false)
        GlobalConfig.clear_cache
      end

      it 'returns the challenge for the global token' do
        verify_with(global_token)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include('4242')
      end

      it 'returns 403 for a wrong token' do
        verify_with('wrong')

        expect(response).to have_http_status(:forbidden)
        expect(response.body).not_to include('4242')
      end

      it 'returns 403 without a token' do
        verify_with(nil)

        expect(response).to have_http_status(:forbidden)
      end

      it 'does not accept the verify token of an inbox' do
        verify_with(channel_a.provider_config['webhook_verify_token'])

        expect(response).to have_http_status(:forbidden)
      end
    end

    context 'without the verify token in Super Admin' do
      before do
        InstallationConfig.where(name: 'WHATSAPP_WEBHOOK_VERIFY_TOKEN').delete_all
        GlobalConfig.clear_cache
      end

      it 'returns 403 and logs why, even for the token of an inbox' do
        allow(Rails.logger).to receive(:warn)
        verify_with(channel_a.provider_config['webhook_verify_token'])

        expect(response).to have_http_status(:forbidden)
        expect(response.body).not_to include('4242')
        expect(Rails.logger).to have_received(:warn).with(/no webhook verify token set in Super Admin/)
      end
    end
  end

  describe 'POST /webhooks/whatsapp' do
    it 'splits one payload with two accounts and enqueues each part for its own inbox' do
      expect(channel_a.account_id).not_to eq(channel_b.account_id)
      change_a = change_for(channel_a, value: { messages: [{ id: 'wamid.a', type: 'text', text: { body: 'Oi' } }] })
      status_a = change_for(channel_a, value: { statuses: [{ id: 'wamid.a0', status: 'read' }] })
      change_b = change_for(channel_b, field: 'calls', value: { calls: [{ id: 'wacid.b', event: 'connect' }] })
      body = payload_with({ id: 'waba-a', changes: [change_a, status_a] }, { id: 'waba-b', changes: [change_b] }).to_json

      post_unified(body, signature: signature_for(body, secret_b))
      # One app signs the whole POST; both inboxes accept it only when it is their own app secret.
      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).once
      expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).with(
        hash_including('phone_number' => channel_b.phone_number,
                       'entry' => [hash_including('id' => 'waba-b', 'changes' => [change_b.deep_stringify_keys])])
      )
    end

    it 'enqueues every change of every inbox when the installation app secret signs the payload' do
      change_a = change_for(channel_a, value: { messages: [{ id: 'wamid.a', type: 'text' }] })
      status_a = change_for(channel_a, value: { statuses: [{ id: 'wamid.a0', status: 'read' }] })
      change_b = change_for(channel_b, value: { statuses: [{ id: 'wamid.b', status: 'delivered' }] })
      body = payload_with({ id: 'waba-a', changes: [change_a, status_a] }, { id: 'waba-b', changes: [change_b] }).to_json

      with_modified_env WHATSAPP_APP_SECRET: 'installation-secret' do
        post_unified(body, signature: signature_for(body, 'installation-secret'))
      end

      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).exactly(3).times
      [[change_a, channel_a, 'waba-a'], [status_a, channel_a, 'waba-a'], [change_b, channel_b, 'waba-b']].each do |change, channel, waba|
        expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).with(
          'object' => 'whatsapp_business_account',
          'entry' => [{ 'id' => waba, 'changes' => [change.deep_stringify_keys] }],
          'phone_number' => channel.phone_number
        )
      end
    end

    it 'routes by phone_number_id when the display number is in another format' do
      change = change_for(channel_a, value: { messages: [{ id: 'wamid.a', type: 'text' }] })
      change[:value][:metadata][:display_phone_number] = '55 21 0000-0000'
      body = payload_with({ id: 'waba-a', changes: [change] }).to_json

      post_unified(body, signature: signature_for(body, secret_a))

      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).with(hash_including('phone_number' => channel_a.phone_number))
    end

    it 'returns 401 for a wrong signature' do
      body = payload_with({ id: 'waba-a', changes: [change_for(channel_a)] }).to_json

      post_unified(body, signature: 'sha256=invalid')

      expect(response).to have_http_status(:unauthorized)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    it 'returns 401 for an unsigned payload' do
      body = payload_with({ id: 'waba-a', changes: [change_for(channel_a)] }).to_json

      post_unified(body)

      expect(response).to have_http_status(:unauthorized)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    describe 'activity for the Verificar webhook check' do
      let(:activity) { Whatsapp::WebhookActivity.new(channel_a).read }

      before { Redis::Alfred.delete(format(Redis::Alfred::WHATSAPP_WEBHOOK_ACTIVITY, channel_id: channel_a.id)) }

      it 'remembers the last accepted webhook of the inbox' do
        body = payload_with({ id: 'waba-a', changes: [change_for(channel_a, field: 'messages')] }).to_json

        post_unified(body, signature: signature_for(body, secret_a))

        expect(activity[:last_event]).to include(field: 'messages', signed: true)
        expect(activity[:last_failure]).to be_nil
      end

      it 'remembers a refused webhook with an invalid signature, without the content' do
        value = { messages: [{ id: 'wamid.x', text: { body: 'segredo' } }] }
        body = payload_with({ id: 'waba-a', changes: [change_for(channel_a, value: value)] }).to_json

        post_unified(body, signature: 'sha256=invalid')

        expect(response).to have_http_status(:unauthorized)
        expect(activity[:last_event]).to be_nil
        expect(activity[:last_failure]).to include(reason: 'invalid_signature', field: 'messages', detail: 'secret_mismatch', count: 1)
        expect(activity.to_s).not_to include('segredo')
        expect(activity.to_s).not_to include('sha256=invalid')
      end

      it 'tells when Meta sent no signature at all' do
        body = payload_with({ id: 'waba-a', changes: [change_for(channel_a, field: 'messages')] }).to_json

        post_unified(body)

        expect(response).to have_http_status(:unauthorized)
        expect(activity[:last_failure]).to include(reason: 'invalid_signature', detail: 'signature_missing')
      end
    end

    # Two Meta apps subscribed to the same WhatsApp account: both send every event, each with its own signature.
    describe 'copy sent by another Meta app' do
      let(:change) { change_for(channel_a, value: { messages: [{ id: 'wamid.copy', type: 'text', text: { body: 'Olá, ação' } }] }) }
      let(:body) { payload_with({ id: 'waba-a', changes: [change] }).to_json }
      let(:audit) { InboundWebhookDelivery.order(:id).last }

      def post_copy(content = body)
        post_unified(content, signature: signature_for(content, 'another-app-secret'))
      end

      it 'is acknowledged without being processed after the original was accepted', :aggregate_failures do
        post_unified(body, signature: signature_for(body, secret_a))
        post_copy

        expect(response).to have_http_status(:ok)
        expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).once
        expect(audit).to have_attributes(audit_status: :ignored, audit_reason: 'repeated_from_other_app')
      end

      it 'is refused while the original has not arrived, and acknowledged when Meta repeats it later', :aggregate_failures do
        post_copy
        expect(response).to have_http_status(:unauthorized)
        expect(audit).to have_attributes(audit_status: :rejected, audit_reason: 'invalid_app_signature')
        expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)

        post_unified(body, signature: signature_for(body, secret_a))
        post_copy
        expect(response).to have_http_status(:ok)
        expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).once
      end

      it 'is recognized when the other app groups the events in another way', :aggregate_failures do
        second = change_for(channel_a, value: { statuses: [{ id: 'wamid.copy2', status: 'read' }] })
        [change, second].each do |item|
          content = payload_with({ id: 'waba-a', changes: [item] }).to_json
          post_unified(content, signature: signature_for(content, secret_a))
        end
        post_copy(payload_with({ id: 'waba-a', changes: [change, second] }).to_json)

        expect(response).to have_http_status(:ok)
        expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).twice
      end

      it 'is refused when any part of it is new', :aggregate_failures do
        post_unified(body, signature: signature_for(body, secret_a))
        new_change = change_for(channel_a, value: { messages: [{ id: 'wamid.new', type: 'text' }] })
        post_copy(payload_with({ id: 'waba-a', changes: [change, new_change] }).to_json)

        expect(response).to have_http_status(:unauthorized)
        expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).once
      end

      it 'is refused when one character changed' do
        post_unified(body, signature: signature_for(body, secret_a))
        post_copy(body.sub('wamid.copy', 'wamid.c0py'))

        expect(response).to have_http_status(:unauthorized)
      end

      it 'does not use what another inbox accepted', :aggregate_failures do
        registry = Whatsapp::AcceptedWebhookRegistry.new
        part = Whatsapp::UnifiedWebhookRouter::Part.new(channel: channel_a, field: 'messages', payload: { object: 'x' })
        registry.remember(part)

        expect(registry.accepted?(part)).to be(true)
        expect(registry.accepted?(Whatsapp::UnifiedWebhookRouter::Part.new(**part.to_h, channel: channel_b))).to be(false)
      end

      it 'is not recognized from a webhook accepted without a checked signature', :aggregate_failures do
        channel_a.update_column(:provider_config, # rubocop:disable Rails/SkipsModelValidations
                                channel_a.provider_config.except('app_secret').merge('source' => 'manual'))
        post_copy
        expect(response).to have_http_status(:ok)

        channel_a.update_column(:provider_config, channel_a.provider_config.merge('app_secret' => secret_a)) # rubocop:disable Rails/SkipsModelValidations
        post_copy
        expect(response).to have_http_status(:unauthorized)
      end

      it 'is refused again after the record expires' do
        post_unified(body, signature: signature_for(body, secret_a))
        key = Redis::Alfred.scan_each(match: "WHATSAPP_ACCEPTED_WEBHOOK::#{channel_a.id}::*").first
        expect(Redis::Alfred.ttl(key)).to be_between(1, 7.days.to_i)
        Redis::Alfred.delete(key)
        post_copy

        expect(response).to have_http_status(:unauthorized)
      end

      it 'keeps receiving and refusing as before when Redis fails', :aggregate_failures do
        allow(Redis::Alfred).to receive(:set).and_raise(Redis::CannotConnectError)
        allow(Redis::Alfred).to receive(:exists?).and_raise(Redis::CannotConnectError)

        post_unified(body, signature: signature_for(body, secret_a))
        expect(response).to have_http_status(:ok)
        post_copy
        expect(response).to have_http_status(:unauthorized)
      end

      it 'is answered the same way when the audit cannot write' do
        allow(InboundWebhooks::Audit).to receive(:receive).and_return(nil)
        post_unified(body, signature: signature_for(body, secret_a))
        post_copy

        expect(response).to have_http_status(:ok)
      end
    end

    it 'returns 401 when the payload is signed with another inbox app secret only' do
      body = payload_with({ id: 'waba-a', changes: [change_for(channel_a)] }).to_json
      channel_b

      post_unified(body, signature: signature_for(body, secret_b))

      expect(response).to have_http_status(:unauthorized)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    it 'acknowledges an unknown number with 200 and only logs it' do
      unknown = { field: 'messages', value: { metadata: { display_phone_number: '15550009999', phone_number_id: '999999' } } }
      body = payload_with({ id: 'waba-x', changes: [unknown] }).to_json
      allow(Rails.logger).to receive(:warn)

      post_unified(body, signature: 'sha256=whatever')

      expect(response).to have_http_status(:ok)
      expect(Rails.logger).to have_received(:warn).with(a_string_including('ignored: unknown number'))
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    it 'acknowledges a number in INACTIVE_WHATSAPP_NUMBERS with 200 without processing' do
      allow(GlobalConfig).to receive(:get_value).and_call_original
      allow(GlobalConfig).to receive(:get_value).with('INACTIVE_WHATSAPP_NUMBERS').and_return(channel_a.phone_number)
      body = payload_with({ id: 'waba-a', changes: [change_for(channel_a)] }).to_json

      post_unified(body, signature: signature_for(body, secret_a))

      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    it 'acknowledges an inbox of a suspended account with 200 without processing' do
      channel_a.account.update!(status: :suspended)
      body = payload_with({ id: 'waba-a', changes: [change_for(channel_a)] }).to_json

      post_unified(body, signature: signature_for(body, secret_a))

      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    it 'processes the active inbox and skips the inactive one in the same payload' do
      channel_b.account.update!(status: :suspended)
      body = payload_with({ id: 'waba-a', changes: [change_for(channel_a)] }, { id: 'waba-b', changes: [change_for(channel_b)] }).to_json

      post_unified(body, signature: signature_for(body, secret_a))

      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).once
      expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).with(hash_including('phone_number' => channel_a.phone_number))
    end

    it 'never processes a WAHA inbox' do
      waha = create_waha_channel
      waha.update_column(:provider_config, waha.provider_config.merge('phone_number_id' => '3003', 'app_secret' => 'waha')) # rubocop:disable Rails/SkipsModelValidations
      body = payload_with({ id: 'waba-w', changes: [change_for(waha.reload)] }).to_json

      with_modified_env WHATSAPP_APP_SECRET: 'installation-secret' do
        post_unified(body, signature: signature_for(body, 'installation-secret'))
      end

      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    it 'skips tracking events like the per-number route' do
      body = payload_with({ id: 'waba-a', changes: [change_for(channel_a, field: 'tracking_events')] }).to_json

      post_unified(body, signature: signature_for(body, secret_a))

      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    it 'acknowledges payloads that are not from WhatsApp Business' do
      post_unified({ object: 'page', entry: [] }.to_json)

      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end

    it 'keeps accepting a manual inbox whose app secret is still pending' do
      pending = cloud_channel(phone_number: '+5531000000003', phone_number_id: '3003')
      pending.update_column(:provider_config, pending.provider_config.except('source', 'app_secret')) # rubocop:disable Rails/SkipsModelValidations
      body = payload_with({ id: 'waba-p', changes: [change_for(pending.reload)] }).to_json

      post_unified(body)

      expect(response).to have_http_status(:ok)
      expect(Webhooks::WhatsappEventsJob).to have_received(:perform_later).with(hash_including('phone_number' => pending.phone_number))
    end

    it 'answers 410 on the per-number route for a WhatsApp Cloud number' do
      body = payload_with({ id: 'waba-a', changes: [change_for(channel_a)] }).to_json

      headers = { 'CONTENT_TYPE' => 'application/json', 'X-Hub-Signature-256' => signature_for(body, secret_a) }
      post "/webhooks/whatsapp/#{channel_a.phone_number}", params: body, headers: headers

      expect(response).to have_http_status(:gone)
      expect(Webhooks::WhatsappEventsJob).not_to have_received(:perform_later)
    end
  end

  describe 'end to end with the events job' do
    it 'creates the message in the inbox of each account' do
      allow(Webhooks::WhatsappEventsJob).to receive(:perform_later).and_call_original
      stub_request(:get, /graph\.facebook\.com/).to_return(status: 200, body: '{}', headers: { 'Content-Type' => 'application/json' })
      message = lambda do |id, text|
        { messages: [{ id: id, from: '5521999990000', timestamp: Time.current.to_i.to_s, type: 'text', text: { body: text } }],
          contacts: [{ wa_id: '5521999990000', profile: { name: 'Cliente Teste' } }] }
      end
      body = payload_with(
        { id: 'waba-a', changes: [change_for(channel_a, value: message.call('wamid.A1', 'Oi conta A'))] },
        { id: 'waba-b', changes: [change_for(channel_b, value: message.call('wamid.B1', 'Oi conta B'))] }
      ).to_json

      with_modified_env WHATSAPP_APP_SECRET: 'installation-secret' do
        perform_enqueued_jobs(only: Webhooks::WhatsappEventsJob) do
          post_unified(body, signature: signature_for(body, 'installation-secret'))
        end
      end

      expect(response).to have_http_status(:ok)
      expect(channel_a.inbox.messages.pluck(:content)).to eq(['Oi conta A'])
      expect(channel_b.inbox.messages.pluck(:content)).to eq(['Oi conta B'])
      expect(channel_a.inbox.messages.first.account_id).to eq(channel_a.account_id)
      expect(channel_b.inbox.messages.first.account_id).to eq(channel_b.account_id)
    end
  end
end
