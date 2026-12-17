require 'rails_helper'

RSpec.describe 'Account modules on the account API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:conversation) { create(:conversation, account: account) }
  let(:base) { "/api/v1/accounts/#{account.id}" }

  # One endpoint of each module (new_reports is gated by the reports thread).
  let(:endpoints) do
    {
      'agent_bots' => 'agent_bots',
      'ai_agents' => 'crm/ai_agents',
      'crm_funnels' => 'crm/funnels',
      'crm_leads' => 'crm/lead_sources',
      'crm_ads' => 'crm/ads',
      'whatsapp_calls' => 'whatsapp_voice_calls',
      'whatsapp_flows' => 'whatsapp_flows',
      'conversation_pdf_export' => "conversations/#{conversation.display_id}/exports",
      'support_cases' => 'support_cases',
      'crm_followups' => 'crm/followup_flows'
    }
  end

  it 'refuses each module with 403 while it is off and answers again once it is on' do
    endpoints.each do |name, path|
      account.disable_features!(name)
      get "#{base}/#{path}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:forbidden), "#{name} should be refused while off"
      expect(response.parsed_body).to include('code' => 'module_disabled',
                                              'error' => "The #{AccountModules.label(name, locale: :en)} module is not enabled for this account.")

      account.enable_features!(name)
      get "#{base}/#{path}", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok), "#{name} should answer while on (got #{response.status})"
    end
  end

  it 'sends the modules that are on in the account payload features' do
    account.disable_features!('crm_ads')

    get base, headers: admin.create_new_auth_token, as: :json

    features = response.parsed_body['features']
    expect(features).to include('ai_agents' => true, 'new_reports' => true)
    expect(features).not_to have_key('crm_ads')
  end

  it 'answers in the account language' do
    account.update!(locale: 'pt_BR')
    account.disable_features!('support_cases')

    get "#{base}/support_cases", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['error']).to eq('O módulo Casos não está ativo nesta conta.')
  end

  it 'keeps the data while a module is off and shows it again once it is on' do
    funnel = create(:crm_funnel, :with_stages, account: account)
    support_case = SupportCase.create!(conversation: conversation, title: 'Verificar entrega', details: 'Confirmar com o cliente')
    flow = create(:crm_followup_flow, account: account)

    account.disable_features!('crm_funnels', 'support_cases', 'crm_followups')
    get "#{base}/crm/funnels", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)
    expect([funnel, support_case, flow].map { |record| record.class.exists?(record.id) }).to all(be(true))

    account.enable_features!('crm_funnels', 'support_cases', 'crm_followups')
    get "#{base}/crm/funnels", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body.to_s).to include(funnel.name)
    get "#{base}/support_cases/#{support_case.id}", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    get "#{base}/crm/followup_flows/#{flow.id}", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
  end

  describe 'bot tokens' do
    let(:bot) { create(:agent_bot, account: account) }
    let(:ai_bot) { create(:agent_bot, account: account, bot_config: { 'crm_ai_agent' => 1 }) }

    def show_conversation(token)
      get "#{base}/conversations/#{conversation.display_id}", headers: { api_access_token: token }, as: :json
    end

    it 'refuses a robot while agent_bots is off' do
      account.disable_features!('agent_bots')
      show_conversation(bot.access_token.token)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body['code']).to eq('module_disabled')

      account.enable_features!('agent_bots')
      show_conversation(bot.access_token.token)
      expect(response).not_to have_http_status(:forbidden)
    end

    it 'refuses the bot of an AI agent while ai_agents is off, even with agent_bots on' do
      account.disable_features!('ai_agents')
      show_conversation(ai_bot.access_token.token)

      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body['code']).to eq('module_disabled')
    end
  end

  describe 'public lead address' do
    let(:source) { create(:crm_lead_source, :active, account: account) }

    it 'answers 404 while crm_leads is off' do
      account.disable_features!('crm_leads')

      expect do
        post "/crm/leads/#{source.token}", params: { name: 'Maria Souza', email: 'maria@example.com' }.to_json,
                                           headers: { 'CONTENT_TYPE' => 'application/json' }
      end.not_to change(Contact, :count)
      expect(response).to have_http_status(:not_found)
    end
  end
end
