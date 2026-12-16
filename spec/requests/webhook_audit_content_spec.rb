require 'rails_helper'

RSpec.describe 'Webhook audit content', type: :request do
  let(:audit_path) { '/super_admin/webhook_audits' }
  let(:filtered) { WebhookAudits::Content::FILTERED }

  describe 'recording an inbound webhook' do
    it 'keeps method, URL, IP, headers, body and our answer, with secrets filtered' do
      post '/webhooks/telegram/123456:fixture-bot-token?token=fixture-query-token&page=1',
           params: { update_id: 1, message: { text: 'fixture-text' }, password: 'fixture-password' }.to_json,
           headers: { 'CONTENT_TYPE' => 'application/json', 'Authorization' => 'Bearer fixture-bearer',
                      'X-Telegram-Bot-Api-Secret-Token' => 'fixture-header-secret', 'REMOTE_ADDR' => '203.0.113.9' }

      delivery = InboundWebhookDelivery.last
      request_data = delivery.request_data
      expect(request_data).to include('method' => 'POST', 'ip' => '203.0.113.9')
      expect(request_data['url']).to end_with("/webhooks/telegram/#{filtered}?token=#{filtered}&page=1")
      expect(request_data['headers']).to include('Authorization' => filtered, 'X-Telegram-Bot-Api-Secret-Token' => filtered,
                                                 'Content-Type' => 'application/json')
      expect(JSON.parse(request_data.dig('body', 'text'))).to include('message' => { 'text' => 'fixture-text' }, 'password' => filtered)
      expect(delivery.response_data).to include('status' => 200)
      expect(delivery.response_data['headers']).to be_present
      expect(delivery.attributes.to_s).not_to include('fixture-bot-token', 'fixture-query-token', 'fixture-bearer',
                                                      'fixture-header-secret', 'fixture-password')
    end

    it 'keeps the body of a rejected Facebook webhook and the answer we gave' do
      with_modified_env(FB_APP_SECRET: '') do
        post '/bot', params: { object: 'page', entry: [{ id: 'fixture-page', messaging: [] }] }.to_json,
                     headers: { 'CONTENT_TYPE' => 'application/json', 'X-Hub-Signature-256' => 'sha256=fixture-signature' }
      end

      delivery = InboundWebhookDelivery.last
      expect(delivery).to have_attributes(provider: 'facebook', http_status: 400)
      expect(delivery.request_data.dig('body', 'text')).to include('fixture-page')
      expect(delivery.request_data['headers']).to include('X-Hub-Signature-256' => filtered)
      expect(delivery.response_data['status']).to eq(400)
      expect(delivery.attributes.to_s).not_to include('fixture-signature')
    end

    it 'leaves the request untouched for the app after reading it' do
      app = lambda do |env|
        [200, { 'content-type' => 'text/plain' }, [env['rack.input'].read]]
      end
      env = Rack::MockRequest.env_for('/webhooks/twitter', :method => 'POST', :input => 'fixture-body', 'CONTENT_TYPE' => 'text/plain')

      status, _headers, body = InboundWebhooks::RequestAudit.new(app).call(env)

      expect([status, body.to_ary.join]).to eq([200, 'fixture-body'])
      expect(InboundWebhookDelivery.last.response_data.dig('body', 'text')).to eq('fixture-body')
    end
  end

  describe 'detail page' do
    let!(:inbound) do
      InboundWebhookDelivery.create!(
        provider: 'facebook', http_status: 400,
        request_data: { 'method' => 'POST', 'url' => 'https://chat.example.com/bot', 'ip' => '203.0.113.9',
                        'headers' => { 'Content-Type' => 'application/json', 'X-Hub-Signature-256' => filtered },
                        'body' => { 'content_type' => 'application/json', 'size' => 30, 'truncated' => false,
                                    'text' => '{"object":"page","entry":[{"id":"fixture-page"}]}' } },
        response_data: { 'status' => 400, 'headers' => { 'content-type' => 'text/plain' },
                         'body' => { 'text' => 'Error checking message integrity', 'truncated' => false },
                         'error' => { 'class' => 'Facebook::Messenger::BadRequestError', 'message' => 'Error checking message integrity' } }
      )
    end

    it 'is only for Super Admin' do
      sign_in(create(:user))

      get "#{audit_path}/#{inbound.id}"

      expect(response).to have_http_status(:redirect)
    end

    it 'shows the request, the answer and a cURL without secrets' do
      sign_in(create(:super_admin), scope: :super_admin)

      with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get "#{audit_path}/#{inbound.id}" }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('Requisição', 'Resposta', 'IP de origem', '203.0.113.9', 'X-Hub-Signature-256', filtered,
                                       'fixture-page', 'Error checking message integrity', 'Copiar', 'curl -X POST')
      expect(response.body).to include('<span class="text-n-blue-11">&quot;object&quot;</span>:')
      expect(response.body[%r{curl -X POST.*?</pre>}m]).not_to include('X-Hub-Signature-256')
    end

    it 'links each row of the list to its detail and filters by HTTP code' do
      ok = InboundWebhookDelivery.create!(provider: 'waha', http_status: 200)
      sign_in(create(:super_admin), scope: :super_admin)

      get audit_path, params: { http: '4xx' }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("data-row-url=\"/super_admin/webhook_audits/#{inbound.id}?direction=inbound\"")
      expect(response.body).not_to include("/super_admin/webhook_audits/#{ok.id}?direction=inbound")
    end

    it 'shows each attempt of a sent webhook' do
      delivery = OutboundWebhookDelivery.create!(
        delivery_id: 'fixture-delivery', kind: 'account_webhook', state: :delivered, http_status: 200, attempts: 2,
        request_data: { 'method' => 'POST', 'url' => 'https://hooks.example.com/in?token=[FILTRADO]',
                        'headers' => { 'Content-Type' => 'application/json' },
                        'body' => { 'text' => '{"event":"message_created"}', 'truncated' => false } },
        attempts_data: [
          { 'at' => 2.minutes.ago.iso8601, 'state' => 'retrying', 'http_status' => 500,
            'response' => { 'status' => 500, 'headers' => {}, 'body' => { 'text' => 'fixture-down', 'truncated' => false } } },
          { 'at' => 1.minute.ago.iso8601, 'state' => 'delivered', 'http_status' => 200,
            'response' => { 'status' => 200, 'headers' => {}, 'body' => { 'text' => 'fixture-ok', 'truncated' => false } } }
        ]
      )
      sign_in(create(:super_admin), scope: :super_admin)

      get "#{audit_path}/#{delivery.id}", params: { direction: 'outbound' }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include('https://hooks.example.com/in?token=[FILTRADO]', 'message_created', 'fixture-down', 'fixture-ok')
    end

    it 'says when an older webhook has no content' do
      old = InboundWebhookDelivery.create!(provider: 'waha', http_status: 200)
      sign_in(create(:super_admin), scope: :super_admin)

      with_modified_env(DEFAULT_LOCALE: 'pt_BR') { get "#{audit_path}/#{old.id}" }

      expect(response.body).to include('Sem conteúdo registrado')
    end
  end
end
