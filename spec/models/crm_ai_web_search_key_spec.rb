require 'rails_helper'

RSpec.describe CrmAiWebSearchKey do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }

  it 'keeps the key encrypted and only its last characters in clear' do
    key = create(:crm_ai_web_search_key, account: account, api_key: '  fixture-tavily-key-WxYz ')

    expect(key.reload.api_key).to eq('fixture-tavily-key-WxYz')
    expect(key.api_key_hint).to eq('WxYz')
    expect(key.api_key_updated_at).to be_present
    raw = described_class.connection.select_value("SELECT api_key FROM crm_ai_web_search_keys WHERE id = #{key.id}")
    expect(raw).not_to include('fixture-tavily-key')
  end

  it 'accepts only known services, one key each' do
    create(:crm_ai_web_search_key, account: account, provider: 'tavily')

    expect(build(:crm_ai_web_search_key, account: account, provider: 'tavily')).not_to be_valid
    unknown = build(:crm_ai_web_search_key, account: account, provider: 'google')
    expect(unknown).not_to be_valid
    expect(unknown.errors[:provider]).to include(I18n.t('crm_ai_settings.errors.web_search_provider_invalid'))
  end

  it 'refuses a short key or one with spaces' do
    expect(build(:crm_ai_web_search_key, account: account, api_key: 'short')).not_to be_valid
    expect(build(:crm_ai_web_search_key, account: account, api_key: 'fixture key with spaces')).not_to be_valid
  end

  it 'refuses to store a key without encryption' do
    allow(CrmAiSetting).to receive(:encryption_available?).and_return(false)

    key = build(:crm_ai_web_search_key, account: account)

    expect(key).not_to be_valid
    expect(key.errors[:api_key]).to include(I18n.t('crm_ai_settings.errors.encryption_unavailable'))
  end

  it 'lists the services that are on, in the order of the screen' do
    create(:crm_ai_web_search_key, account: account, provider: 'serpapi')
    create(:crm_ai_web_search_key, account: account, provider: 'firecrawl')
    create(:crm_ai_web_search_key, account: account, provider: 'brave', enabled: false)

    expect(described_class.usable_providers(account)).to eq(%w[firecrawl serpapi])
  end

  describe 'monthly search limit' do
    let(:key) { create(:crm_ai_web_search_key, account: account, provider: 'serper', monthly_limit: 2) }

    def record_search(status: 'ok', provider: 'serper', at: Time.current)
      create(:crm_ai_usage, account: account, feature: 'web_search', provider: provider, status: status, created_at: at)
    end

    it 'accepts no limit or a positive whole number' do
      expect(build(:crm_ai_web_search_key, account: account, monthly_limit: nil)).to be_valid
      expect(build(:crm_ai_web_search_key, account: account, monthly_limit: 0)).not_to be_valid
      expect(build(:crm_ai_web_search_key, account: account, monthly_limit: 2.5)).not_to be_valid
      expect(build(:crm_ai_web_search_key, account: account, monthly_limit: 10_000_000)).not_to be_valid
    end

    it 'counts only the searches of this service that worked this month' do
      record_search
      record_search(status: 'error')
      record_search(provider: 'tavily')
      record_search(at: 2.months.ago)

      expect(key.searches_this_month).to eq(1)
      expect(key.monthly_limit_reached?).to be(false)

      record_search
      expect(key.monthly_limit_reached?).to be(true)
    end

    it 'never stops a key without a limit' do
      key.update!(monthly_limit: nil)
      3.times { record_search }

      expect(key.monthly_limit_reached?).to be(false)
    end
  end
end
