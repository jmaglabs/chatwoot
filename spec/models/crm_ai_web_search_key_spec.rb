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
end
