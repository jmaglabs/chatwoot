require 'rails_helper'

# Every call to a search service is simulated with WebMock: no real key, no real search.
RSpec.describe 'CRM AI web search keys API', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_web_search_keys" }
  let(:fixture_key) { 'fixture-web-search-key-9xYz' }

  def save_key(provider, headers: admin.create_new_auth_token, **attributes)
    put "#{path}/#{provider}", params: { crm_ai_web_search_key: attributes }, headers: headers, as: :json
  end

  def provider_row(provider)
    response.parsed_body['web_search']['providers'].find { |row| row['id'] == provider }
  end

  describe 'PUT /crm/ai_web_search_keys/:provider' do
    it 'saves the key and returns only its end' do
      save_key('tavily', api_key: fixture_key)

      expect(response).to have_http_status(:ok)
      expect(provider_row('tavily')).to include('key_present' => true, 'key_hint' => '9xYz', 'enabled' => true, 'reads_pages' => true)
      expect(provider_row('brave')).to include('key_present' => false, 'enabled' => false, 'reads_pages' => false)
      expect(response.body).not_to include('fixture-')
      expect(response.parsed_body['web_search']['providers'].pluck('id')).to eq(%w[tavily firecrawl brave exa serpapi serper])
    end

    it 'turns a service off and on and keeps the key when the field comes blank' do
      key = create(:crm_ai_web_search_key, account: account, provider: 'firecrawl', api_key: fixture_key)

      save_key('firecrawl', api_key: '', enabled: false)

      expect(response).to have_http_status(:ok)
      expect(key.reload).to have_attributes(api_key: fixture_key, enabled: false)
      expect(provider_row('firecrawl')).to include('enabled' => false, 'key_present' => true)
    end

    it 'saves the monthly search limit of Serper and clears it when it comes blank' do
      save_key('serper', api_key: fixture_key, monthly_limit: 500)

      expect(response).to have_http_status(:ok)
      expect(CrmAiWebSearchKey.find_by(account: account, provider: 'serper').monthly_limit).to eq(500)
      expect(provider_row('serper')).to include('key_present' => true, 'monthly_limit' => 500, 'searches_this_month' => 0)

      save_key('serper', api_key: '', monthly_limit: '')

      expect(CrmAiWebSearchKey.find_by(account: account, provider: 'serper').monthly_limit).to be_nil
      expect(provider_row('serper')).to include('monthly_limit' => nil)
    end

    it 'refuses a monthly limit that is not a positive number' do
      save_key('serper', api_key: fixture_key, monthly_limit: -3)

      expect(response).to have_http_status(:unprocessable_content)
      expect(CrmAiWebSearchKey.count).to eq(0)
    end

    it 'asks for the key on the first save' do
      save_key('exa', api_key: '')

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_settings.errors.api_key_blank'))
    end

    it 'answers not found for an unknown service' do
      save_key('google', api_key: fixture_key)

      expect(response).to have_http_status(:not_found)
    end

    it 'is only for administrators' do
      save_key('tavily', api_key: fixture_key, headers: agent.create_new_auth_token)

      expect(response).to have_http_status(:unauthorized)
      expect(CrmAiWebSearchKey.count).to eq(0)
    end
  end

  describe 'DELETE /crm/ai_web_search_keys/:provider' do
    it 'removes the key and the account choice of that service' do
      create(:crm_ai_web_search_key, account: account, provider: 'tavily')
      create(:crm_ai_web_search_key, account: account, provider: 'firecrawl')
      CrmAiSetting.for(account).tap do |setting|
        setting.assign_attributes(web_search_provider: 'tavily', web_search_fallback_provider: 'firecrawl')
      end.save!

      delete "#{path}/tavily", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(CrmAiWebSearchKey.where(account: account).pluck(:provider)).to eq(['firecrawl'])
      expect(response.parsed_body['settings']).to include('web_search_provider' => nil, 'web_search_fallback_provider' => 'firecrawl')
    end
  end

  describe 'POST /crm/ai_web_search_keys/:provider/test_connection' do
    it 'shows a clear error when there is no key' do
      post "#{path}/tavily/test_connection", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('ok' => false, 'error_code' => 'no_key')
      expect(a_request(:any, /tavily/)).not_to have_been_made
    end

    it 'tests the saved key' do
      create(:crm_ai_web_search_key, account: account, provider: 'tavily', api_key: fixture_key)
      stub = stub_request(:post, 'https://api.tavily.com/search').with(headers: { 'Authorization' => "Bearer #{fixture_key}" })
                                                                 .to_return(status: 200, body: { results: [] }.to_json)

      post "#{path}/tavily/test_connection", headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('ok' => true, 'error_code' => nil)
      expect(stub).to have_been_requested
      expect(CrmAiUsage.count).to eq(0)
    end

    it 'tests a key typed and not saved yet, and reports a wrong one' do
      stub_request(:post, 'https://api.firecrawl.dev/v2/search').to_return(status: 401, body: '{}')

      post "#{path}/firecrawl/test_connection", params: { api_key: fixture_key }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to eq('ok' => false, 'error_code' => 'invalid_key')
      expect(CrmAiWebSearchKey.count).to eq(0)
    end
  end
end
