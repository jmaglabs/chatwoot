require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Crm::AiEvolution', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_evolution" }

  describe 'GET /crm/ai_evolution' do
    it 'needs a signed in user' do
      get path

      expect(response).to have_http_status(:unauthorized)
    end

    # Pundit refusals answer 401 in this app (RequestExceptionHandler).
    it 'is not for agents' do
      get path, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'is not for people of another account' do
      outsider = create(:user, account: create(:account), role: :administrator)

      get path, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    context 'with an administrator' do
      let(:ai_agent) { create(:crm_ai_agent, account: account, name: 'Assistente') }
      let(:conversation) { create(:conversation, account: account) }

      before do
        create(:crm_ai_usage, account: account, source_type: 'CrmAiAgent', source_id: ai_agent.id, created_at: 1.day.ago)
        create(:crm_ai_usage, account: account, status: 'error', error_code: 'timeout', source_type: 'CrmAiAgent',
                              source_id: ai_agent.id, conversation: conversation, created_at: 2.days.ago)
        create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: ai_agent, reason: 'customer_asked',
                                summary: 'Cliente quer falar com o financeiro', created_at: 1.hour.ago)
        get path, headers: admin.create_new_auth_token, params: { days: 7 }
      end

      it 'shows the numbers of each agent in this and the previous period' do
        expect(response).to have_http_status(:ok)
        body = response.parsed_body
        expect(body['period']).to include('days' => 7)
        expect(body['agents'].size).to eq(1)
        expect(body['agents'].first).to include('id' => ai_agent.id, 'name' => 'Assistente')
        expect(body['agents'].first['current']).to include('replies' => 1, 'errors' => 1, 'blocked' => 0, 'handoffs' => 1)
        expect(body['agents'].first['current']['handoffs_by_reason']).to include('customer_asked' => 1)
        expect(body['agents'].first['previous']).to include('replies' => 0)
      end

      it 'lists where the AI failed and the errors by code' do
        body = response.parsed_body
        expect(body['failures'].pluck('kind')).to eq(%w[handoff error])
        expect(body['failures'].first).to include('reason' => 'customer_asked', 'agent_name' => 'Assistente',
                                                  'conversation_display_id' => conversation.display_id,
                                                  'summary' => 'Cliente quer falar com o financeiro')
        expect(body['failures'].first['created_at']).to be_present
        expect(body['failures'].second).to include('feature' => 'agent', 'error_code' => 'timeout', 'agent_name' => 'Assistente')
        expect(body['errors_by_code']).to eq([{ 'feature' => 'agent', 'error_code' => 'timeout', 'count' => 1 }])
      end
    end

    it 'never shows data of another account' do
      other = create(:account)
      other_agent = create(:crm_ai_agent, account: other, name: 'Agente de outra conta')
      create(:crm_ai_usage, account: other, status: 'error', error_code: 'timeout', source_type: 'CrmAiAgent',
                            source_id: other_agent.id, created_at: 1.day.ago)
      create(:crm_ai_handoff, account: other, crm_ai_agent: other_agent, created_at: 1.day.ago)

      get path, headers: admin.create_new_auth_token

      body = response.parsed_body
      expect(body['agents']).to eq([])
      expect(body['failures']).to eq([])
      expect(body['errors_by_code']).to eq([])
      expect(response.body).not_to include('Agente de outra conta')
    end

    it 'uses 30 days when the period is not allowed' do
      get path, headers: admin.create_new_auth_token, params: { days: 365 }

      expect(response.parsed_body['period']['days']).to eq(30)
    end
  end
end
