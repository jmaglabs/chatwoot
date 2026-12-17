require 'rails_helper'

RSpec.describe Integrations::ExternalContactLookup::Lookup do
  let(:account) { create(:account) }
  let(:hook) { create(:integrations_hook, :external_contact_lookup, account: account) }
  let(:contact) do
    create(:contact, account: account, name: 'Maria Exemplo', phone_number: '+5541999990000', email: 'maria@example.com', identifier: 'CLI-0001')
  end
  let(:found_body) { { found: true, name: 'Maria Exemplo', fields: [{ label: 'Plano', value: 'Ouro', type: 'badge', color: 'green' }] }.to_json }
  let(:json_headers) { { 'Content-Type' => 'application/json' } }

  before do
    # Load the model first, so `encrypts` follows the real keys of this machine (none in CI).
    Integrations::Hook.name
    allow(Chatwoot).to receive(:encryption_configured?).and_return(true)
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('crm.example.com').and_return(['93.184.216.34'])
    cache_keys.each { |key| Redis::Alfred.delete(key) }
  end

  def cache_keys(pattern = 'external_contact_lookup:*')
    Redis::Alfred.with { |conn| conn.keys(pattern) }
  end

  def stub_endpoint(body: found_body, status: 200, headers: json_headers)
    stub_request(:get, %r{\Ahttps://crm\.example\.com/api/chatwoot/lookup}).to_return(status: status, body: body, headers: headers)
  end

  describe '.query_params_for' do
    it 'sends phone only in E.164 and skips blank values' do
      contact.update!(email: nil, identifier: '')

      expect(described_class.query_params_for(contact)).to eq(phone: '+5541999990000')
    end
  end

  describe '#perform' do
    it 'returns the answer of the external system' do
      stub = stub_endpoint
      outcome = described_class.new(hook: hook, contact: contact).perform

      expect(stub).to have_been_requested
      expect(a_request(:get, /crm\.example\.com/).with(query: { phone: '+5541999990000', email: 'maria@example.com', identifier: 'CLI-0001' }))
        .to have_been_made
      expect(outcome.status).to eq('found')
      expect(outcome.data[:name]).to eq('Maria Exemplo')
      expect(outcome.cached).to be(false)
    end

    it 'does not call the endpoint without phone, e-mail or identifier' do
      contact.update!(phone_number: nil, email: nil, identifier: nil)

      outcome = described_class.new(hook: hook, contact: contact).perform

      expect(outcome.status).to eq('no_data')
      expect(a_request(:any, /.*/)).not_to have_been_made
    end

    it 'caches found and not found answers for 5 minutes' do
      stub_endpoint
      first = described_class.new(hook: hook, contact: contact).perform
      second = described_class.new(hook: hook, contact: contact).perform

      expect(a_request(:get, /crm\.example\.com/)).to have_been_made.once
      expect(second.cached).to be(true)
      expect(second.status).to eq(first.status)
      expect(second.data.deep_symbolize_keys).to eq(first.data)
      expect(Redis::Alfred.ttl(cache_keys.first)).to be_between(1, 300)
    end

    it 'skips the cache when refreshing' do
      stub_endpoint
      described_class.new(hook: hook, contact: contact).perform
      outcome = described_class.new(hook: hook, contact: contact).perform(refresh: true)

      expect(a_request(:get, /crm\.example\.com/)).to have_been_made.twice
      expect(outcome.cached).to be(false)
    end

    it 'does not cache errors' do
      stub_endpoint(status: 500, body: 'erro')
      outcome = described_class.new(hook: hook, contact: contact).perform
      described_class.new(hook: hook, contact: contact).perform

      expect(outcome.status).to eq('error')
      expect(outcome.error_code).to eq('http_status')
      expect(outcome.http_status).to eq(500)
      expect(a_request(:get, /crm\.example\.com/)).to have_been_made.twice
    end

    it 'uses a new cache key when the phone or the settings change' do
      stub_endpoint
      described_class.new(hook: hook, contact: contact).perform

      contact.update!(phone_number: '+5541988887777')
      described_class.new(hook: hook, contact: contact).perform

      hook.update!(settings: hook.settings.merge('system_name' => 'Outro CRM'))
      described_class.new(hook: hook, contact: contact).perform

      expect(a_request(:get, /crm\.example\.com/)).to have_been_made.times(3)
    end

    it 'keeps accounts and contacts apart in the cache key' do
      stub_endpoint
      other_contact = create(:contact, account: account, phone_number: '+5541977776666')
      described_class.new(hook: hook, contact: contact).perform
      described_class.new(hook: hook, contact: other_contact).perform

      expect(cache_keys("external_contact_lookup:#{account.id}:#{contact.id}:*").size).to eq(1)
      expect(cache_keys("external_contact_lookup:#{account.id}:#{other_contact.id}:*").size).to eq(1)
    end

    it 'never changes the contact' do
      stub_endpoint
      expect { described_class.new(hook: hook, contact: contact).perform }.not_to(change { contact.reload.attributes })
    end

    it 'explains a broken contract' do
      stub_endpoint(body: { name: 'Maria' }.to_json)

      outcome = described_class.new(hook: hook, contact: contact).perform

      expect(outcome.status).to eq('error')
      expect(outcome.error_code).to eq('contract_missing_found')
    end

    it 'logs failures without the URL, the token or contact data' do
      stub_endpoint(status: 401, body: 'no')
      logged = []
      allow(Rails.logger).to receive(:warn) { |message| logged << message if message.to_s.include?('external_contact_lookup') }

      outcome = described_class.new(hook: hook, contact: contact).perform

      expect(outcome.error_code).to eq('unauthorized')
      expect(logged.size).to eq(1)
      expect(JSON.parse(logged.first)).to include('event' => 'external_contact_lookup.failed', 'account_id' => account.id,
                                                  'error' => 'UnauthorizedError')
      [hook.access_token, 'crm.example.com', '5541999990000', 'maria@example.com', 'CLI-0001'].each do |secret|
        expect(logged.first).not_to include(secret)
      end
    end
  end
end
