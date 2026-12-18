require 'rails_helper'

RSpec.describe 'CRM AI reply suggestion API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_reply_suggestion" }

  include_context 'with CRM AI account key encryption'

  describe 'GET /crm/ai_reply_suggestion' do
    it 'says why a suggestion cannot be asked yet' do
      get path, headers: agent.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('available' => false, 'reason' => 'provider_missing')
    end

    it 'is available with AI on and the account key' do
      create(:crm_ai_setting, :active, :with_api_key, account: account, monthly_budget_cents: nil)

      get path, headers: agent.create_new_auth_token

      expect(response.parsed_body).to eq('available' => true, 'reason' => nil)
    end

    it 'checks the conversation when it comes: its agent, or AI without an agent' do
      setting = create(:crm_ai_setting, :active, :with_api_key, account: account)
      create(:crm_ai_agent, account: account, provider: 'gemini', model: 'gemini-3.5-flash-lite').crm_ai_agent_inboxes.create!(inbox: inbox)
      other = create(:conversation, account: account)
      headers = admin.create_new_auth_token

      get path, params: { conversation_id: conversation.display_id }, headers: headers
      expect(response.parsed_body).to eq('available' => false, 'reason' => 'provider_missing')

      get path, params: { conversation_id: other.display_id }, headers: headers
      expect(response.parsed_body).to eq('available' => true, 'reason' => nil)

      setting.reload.update!(agentless_provider: nil)
      get path, params: { conversation_id: other.display_id }, headers: headers
      expect(response.parsed_body).to eq('available' => false, 'reason' => 'provider_missing')
    end

    it 'does not answer about a conversation the agent cannot see' do
      get path, params: { conversation_id: conversation.display_id }, headers: agent.create_new_auth_token

      expect(response).to have_http_status(:unauthorized)
    end

    it 'requires a signed in user of the account' do
      get path

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /crm/ai_reply_suggestion' do
    let(:service) { instance_double(Crm::Ai::ReplySuggestion) }

    before { allow(Crm::Ai::ReplySuggestion).to receive(:new).and_return(service) }

    it 'returns the draft to an agent of the inbox' do
      create(:inbox_member, inbox: inbox, user: agent)
      allow(service).to receive(:perform).and_return(Crm::Ai::Result.success(content: 'Rascunho', usage: nil))

      post path, params: { conversation_id: conversation.display_id }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('content' => 'Rascunho')
      expect(Crm::Ai::ReplySuggestion).to have_received(:new).with(conversation: conversation, user: agent)
    end

    it 'refuses an agent who cannot see the conversation' do
      allow(service).to receive(:perform)

      post path, params: { conversation_id: conversation.display_id }, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(service).not_to have_received(:perform)
    end

    it 'does not find conversations of another account' do
      other = create(:conversation, display_id: 4242)

      post path, params: { conversation_id: other.display_id }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'answers 422 with the reason when the call is blocked or fails' do
      allow(service).to receive(:perform).and_return(Crm::Ai::Result.blocked(:over_budget, usage: nil))
      post path, params: { conversation_id: conversation.display_id }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body).to eq('error' => 'blocked', 'reason' => 'over_budget')

      allow(service).to receive(:perform).and_return(Crm::Ai::Result.failure('timeout', usage: nil))
      post path, params: { conversation_id: conversation.display_id }, headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body).to eq('error' => 'failed', 'reason' => 'timeout')
    end
  end
end
