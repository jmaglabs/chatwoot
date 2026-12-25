require 'rails_helper'

RSpec.describe Whatsapp::Waha::SessionService do
  let(:channel) { create_waha_channel }
  let(:session) { channel.provider_config['session'] }
  let(:service) { described_class.new(channel) }

  def stub_session(status, extra = {})
    stub_request(:get, waha_url("/api/sessions/#{session}"))
      .to_return(status: 200, body: { name: session, status: status }.merge(extra).to_json, headers: waha_json_headers)
  end

  describe '#ensure!' do
    it 'creates a missing session with the webhook, HMAC and retries' do
      channel
      WebMock.reset!
      stub_request(:get, waha_url("/api/sessions/#{session}")).to_return(status: 404, body: '{}', headers: waha_json_headers)
      create_request = stub_request(:post, waha_url('/api/sessions'))
                       .to_return(status: 201, body: { name: session, status: 'STARTING' }.to_json, headers: waha_json_headers)

      with_modified_env FRONTEND_URL: 'https://chat.example.test/' do
        service.ensure!
      end

      expect(create_request.with do |request|
        body = JSON.parse(request.body)
        webhook = body['config']['webhooks'].first
        body['start'] == true &&
          webhook['url'] == "https://chat.example.test/webhooks/waha/#{channel.provider_config['webhook_token']}" &&
          webhook['events'] == %w[message.any message.reaction message.ack message.edited message.revoked session.status
                                  group.v2.join group.v2.update] &&
          webhook['hmac'] == { 'key' => channel.provider_config['hmac_key'] } &&
          webhook['retries']['attempts'] == 6 &&
          body['config']['ignore']['groups'] == false && body['config']['ignore']['channels'] == true
      end).to have_been_requested
    end

    it 'updates the webhook of an existing session and starts it when stopped' do
      stub_session('STOPPED')
      update_request = stub_request(:put, waha_url("/api/sessions/#{session}")).to_return(status: 200, body: '{}', headers: waha_json_headers)
      start_request = stub_request(:post, waha_url("/api/sessions/#{session}/start"))
                      .to_return(status: 201, body: { status: 'STARTING' }.to_json, headers: waha_json_headers)

      service.ensure!

      expect(update_request).to have_been_requested
      expect(start_request).to have_been_requested
      expect(channel.reload.provider_config['status']).to eq('STARTING')
    end

    it 'stores the error and re-raises it' do
      stub_request(:get, waha_url("/api/sessions/#{session}")).to_return(status: 401, body: { message: 'Unauthorized' }.to_json,
                                                                         headers: waha_json_headers)

      expect { service.ensure! }.to raise_error(Whatsapp::Waha::Client::Error)
      expect(channel.reload.provider_config['last_error']).to eq('WAHA returned HTTP 401: Unauthorized')
    end
  end

  describe '#state' do
    it 'returns the QR code while WAHA waits for a scan' do
      stub_session('SCAN_QR_CODE')
      stub_request(:get, waha_url("/api/#{session}/auth/qr?format=image"))
        .to_return(status: 200, body: { mimetype: 'image/png', data: 'UVJDT0RF' }.to_json, headers: waha_json_headers)

      state = service.state

      expect(state).to include(status: 'SCAN_QR_CODE', connected: false, qr_code: 'data:image/png;base64,UVJDT0RF')
    end

    it 'returns MISSING when WAHA no longer has the session' do
      stub_request(:get, waha_url("/api/sessions/#{session}")).to_return(status: 404, body: '{}', headers: waha_json_headers)

      expect(service.state).to include(status: 'MISSING', connected: false)
    end

    it 'records the linked number when connected' do
      stub_session('WORKING', me: { id: '5511988887777@c.us', pushName: 'Loja Teste' })

      expect(service.state).to include(status: 'WORKING', connected: true, me_phone: '+5511988887777', me_name: 'Loja Teste', phone_mismatch: false)
    end
  end

  describe 'webhook sync of existing sessions' do
    def hook(events, url = nil)
      { config: { webhooks: [{ url: url || "https://chat.example.test/webhooks/waha/#{channel.provider_config['webhook_token']}", events: events }] } }
    end

    around { |example| with_modified_env(FRONTEND_URL: 'https://chat.example.test') { example.run } }

    it 'schedules one sync when a working session misses events' do
      stub_session('WORKING', hook(%w[message.any message.ack session.status]))

      expect { 2.times { service.state } }.to have_enqueued_job(Whatsapp::Waha::WebhookSyncJob).with(channel.id).once
    end

    it 'schedules a sync when the session points to another Chatwoot URL' do
      stub_session('WORKING', hook(described_class::WEBHOOK_EVENTS, 'https://old.example.test/webhooks/waha/x'))

      expect { service.state }.to have_enqueued_job(Whatsapp::Waha::WebhookSyncJob)
    end

    it 'schedules a sync when the session still ignores groups' do
      outdated = hook(described_class::WEBHOOK_EVENTS)
      outdated[:config][:ignore] = { status: true, groups: true }
      stub_session('WORKING', outdated)

      expect { service.state }.to have_enqueued_job(Whatsapp::Waha::WebhookSyncJob)
    end

    it 'leaves an up to date or disconnected session alone' do
      stub_session('WORKING', hook(described_class::WEBHOOK_EVENTS))
      expect { service.state }.not_to have_enqueued_job(Whatsapp::Waha::WebhookSyncJob)

      stub_session('SCAN_QR_CODE', hook(%w[message.any]))
      stub_request(:get, waha_url("/api/#{session}/auth/qr?format=image")).to_return(status: 404, body: '{}', headers: waha_json_headers)
      expect { service.state }.not_to have_enqueued_job(Whatsapp::Waha::WebhookSyncJob)
    end

    it 'updates the session and sends no disconnection email while WAHA restarts it' do
      stub_session('WORKING', hook(%w[message.any message.ack session.status]))
      update_request = stub_request(:put, waha_url("/api/sessions/#{session}")).to_return(status: 200, body: '{}', headers: waha_json_headers)

      service.sync_webhook!

      expect(update_request.with { |request| JSON.parse(request.body).dig('config', 'webhooks', 0, 'events').include?('message.revoked') })
        .to have_been_requested
      expect { service.apply_status!('STOPPED') }
        .not_to have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer, :whatsapp_disconnect)
    end
  end

  describe '#apply_status!' do
    it 'flags a phone that differs from the inbox number' do
      service.apply_status!('WORKING', { 'id' => '5521977776666@c.us', 'pushName' => 'Outro' })

      expect(channel.reload.provider_config).to include('status' => 'WORKING', 'me_id' => '+5521977776666', 'phone_mismatch' => true)
    end

    it 'asks for reauthorization when the session fails or stops' do
      service.apply_status!('FAILED')

      expect(channel.reload.provider_config['status']).to eq('FAILED')
      expect(channel.reauthorization_required?).to be true
    end

    it 'clears the reauthorization flag once the session works again' do
      channel.prompt_reauthorization!

      service.apply_status!('WORKING')

      expect(channel.reauthorization_required?).to be false
    end

    it 'emails the admins once while the session stays down' do
      expect do
        2.times { service.apply_status!('FAILED') }
        service.apply_status!('STOPPED')
      end.to have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer, :whatsapp_disconnect).once
    end

    it 'emails once while the QR screen polls a stopped session' do
      stub_session('STOPPED')

      expect { 2.times { service.state } }
        .to have_enqueued_mail(AdministratorNotifications::ChannelNotificationsMailer, :whatsapp_disconnect).once
    end

    it 'leaves an authorized inbox alone while the session works' do
      allow(channel).to receive(:reauthorized!)

      service.apply_status!('WORKING')

      expect(channel).not_to have_received(:reauthorized!)
    end

    it 'ignores unknown statuses' do
      service.apply_status!('HACKED')

      expect(channel.reload.provider_config['status']).to eq('STARTING')
    end
  end

  describe '#reconnect!' do
    it 'restarts a session that is not connected' do
      stub_session('FAILED')
      restart = stub_request(:post, waha_url("/api/sessions/#{session}/restart")).to_return(status: 201, body: '{}', headers: waha_json_headers)

      service.reconnect!

      expect(restart).to have_been_requested
    end

    it 'recreates a session that WAHA lost' do
      stub_request(:get, waha_url("/api/sessions/#{session}"))
        .to_return({ status: 404, body: '{}', headers: waha_json_headers },
                   { status: 404, body: '{}', headers: waha_json_headers },
                   { status: 200, body: { status: 'STARTING' }.to_json, headers: waha_json_headers })
      create_request = stub_request(:post, waha_url('/api/sessions')).to_return(status: 201, body: { status: 'STARTING' }.to_json,
                                                                                headers: waha_json_headers)

      expect(service.reconnect!).to include(status: 'STARTING')
      expect(create_request).to have_been_requested.twice # once on channel create, once here
    end
  end

  it 'logs the phone out on disconnect' do
    logout = stub_request(:post, waha_url("/api/sessions/#{session}/logout")).to_return(status: 201, body: '{}', headers: waha_json_headers)
    stub_session('SCAN_QR_CODE')
    stub_request(:get, waha_url("/api/#{session}/auth/qr?format=image")).to_return(status: 422, body: '{}', headers: waha_json_headers)

    expect(service.disconnect!).to include(status: 'SCAN_QR_CODE', qr_code: nil)
    expect(logout).to have_been_requested
  end

  it 'tolerates a session that is already gone on destroy' do
    stub_request(:delete, waha_url("/api/sessions/#{session}")).to_return(status: 404, body: '{}', headers: waha_json_headers)

    expect { service.destroy! }.not_to raise_error
  end
end
