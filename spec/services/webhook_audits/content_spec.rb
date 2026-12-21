require 'rails_helper'

RSpec.describe WebhookAudits::Content do
  let(:filtered) { described_class::FILTERED }

  describe '.headers' do
    it 'filters credentials, cookies, signatures and WAHA or Meta headers' do
      headers = described_class.headers(
        'Authorization' => 'Bearer fixture-bearer', 'Cookie' => 'fixture-cookie', 'Set-Cookie' => ['fixture-set-cookie'],
        'X-Api-Key' => 'fixture-api-key', 'X-Hub-Signature-256' => 'sha256=fixture-hub', 'X-Waha-Session' => 'fixture-waha',
        'X-Webhook-Hmac' => 'fixture-hmac', 'Content-Type' => 'application/json', 'User-Agent' => 'facebookexternalua'
      )

      expect(headers.except('Content-Type', 'User-Agent').values).to all(eq(filtered))
      expect(headers).to include('Content-Type' => 'application/json', 'User-Agent' => 'facebookexternalua')
    end
  end

  describe '.url and .path' do
    it 'filters tokens in the query, in the userinfo and in token paths' do
      url = described_class.url('https://user:fixture-pass@hooks.example.com/hook?access_token=a&hub.verify_token=b&api_key=c&key=d&page=2')

      expect(url).to eq("https://FILTRADO@hooks.example.com/hook?access_token=#{filtered}&hub.verify_token=#{filtered}" \
                        "&api_key=#{filtered}&key=#{filtered}&page=2")
      expect(described_class.path('/webhooks/telegram/123456:fixture-bot-token')).to eq("/webhooks/telegram/#{filtered}")
      expect(described_class.path('/webhooks/waha/fixture-waha-token', 'token=x')).to eq("/webhooks/waha/#{filtered}?token=#{filtered}")
      expect(described_class.path('/webhooks/whatsapp_qr/evolution/fixture-qr-token')).to eq("/webhooks/whatsapp_qr/evolution/#{filtered}")
      expect(described_class.path('/webhooks/whatsapp/+5511999999999')).to eq('/webhooks/whatsapp/+5511999999999')
    end
  end

  describe '.body' do
    it 'filters secret fields at any depth of a JSON body and keeps the rest' do
      raw = { object: 'page', entry: [{ id: '1', changes: [{ password: 'fixture-password', value: 'kept' }] }],
              access_token: 'fixture-token', client_secret: 'fixture-secret' }.to_json

      body = described_class.body(raw, content_type: 'application/json')

      data = JSON.parse(body['text'])
      expect(data).to include('object' => 'page', 'access_token' => filtered, 'client_secret' => filtered)
      expect(data.dig('entry', 0, 'changes', 0)).to eq('password' => filtered, 'value' => 'kept')
      expect(body).to include('content_type' => 'application/json', 'size' => raw.bytesize, 'truncated' => false)
    end

    it 'filters form fields and secrets inside plain text' do
      form = described_class.body('From=%2B5511&Body=oi&AuthToken=fixture-form', content_type: 'application/x-www-form-urlencoded')
      text = described_class.body('password=fixture-pass token: fixture-text Bearer', content_type: 'text/plain')

      expect(form['text']).to eq("From=%2B5511&Body=oi&AuthToken=#{filtered}")
      expect(text['text']).not_to include('fixture-pass', 'fixture-text')
    end

    it 'keeps only the type and size of binary or media bodies' do
      expect(described_class.body("\xFF\xD8\xFF".b, content_type: 'image/jpeg'))
        .to eq('content_type' => 'image/jpeg', 'size' => 3, 'binary' => true)
      expect(described_class.body("\x00\x01raw".b)).to include('binary' => true)
    end

    it 'cuts a body over the limit and says so' do
      body = described_class.body('a' * (described_class::MAX_BODY_BYTES + 10), content_type: 'text/plain')

      expect(body['text'].bytesize).to eq(described_class::MAX_BODY_BYTES)
      expect(body).to include('truncated' => true, 'size' => described_class::MAX_BODY_BYTES + 10)
    end

    it 'filters a cut JSON body as text' do
      body = described_class.body('{"api_key":"fixture-cut","text":"', content_type: 'application/json')

      expect(body['text']).to eq("{\"api_key\":\"#{filtered}\",\"text\":\"")
    end
  end
end
