require 'rails_helper'

RSpec.describe 'Agent Capacity Policies API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:base_url) { "/api/v1/accounts/#{account.id}/agent_capacity_policies" }

  describe 'GET index' do
    it 'rejects unauthenticated requests' do
      get base_url
      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects agents' do
      get base_url, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end

    it 'lists only policies of the account with limits and agent count' do
      policy = create(:agent_capacity_policy, account: account)
      create(:inbox_capacity_limit, agent_capacity_policy: policy, conversation_limit: 7)
      account.account_users.find_by(user: agent).update!(agent_capacity_policy: policy)
      create(:agent_capacity_policy)

      get base_url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:success)
      body = response.parsed_body
      expect(body.length).to eq(1)
      expect(body.first['assigned_agent_count']).to eq(1)
      expect(body.first['inbox_capacity_limits'].first['conversation_limit']).to eq(7)
      expect(body.first['exclusion_rules']).to eq('excluded_labels' => [], 'exclude_older_than_hours' => nil)
    end
  end

  describe 'POST create / PATCH update / DELETE destroy' do
    it 'creates a policy with the payload the dashboard sends' do
      payload = { name: 'Suporte', description: 'Até 5 por caixa',
                  exclusion_rules: { excluded_labels: ['vip'], exclude_older_than_hours: 48 } }

      expect do
        post base_url, params: payload, headers: admin.create_new_auth_token, as: :json
      end.to change(AgentCapacityPolicy.where(account: account), :count).by(1)

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['exclusion_rules']).to eq('excluded_labels' => ['vip'], 'exclude_older_than_hours' => 48)
    end

    it 'returns 422 without a name' do
      post base_url, params: { name: '' }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'updates and destroys a policy' do
      policy = create(:agent_capacity_policy, account: account)

      patch "#{base_url}/#{policy.id}", params: { name: 'Novo nome' }, headers: admin.create_new_auth_token, as: :json
      expect(policy.reload.name).to eq('Novo nome')

      delete "#{base_url}/#{policy.id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      expect(AgentCapacityPolicy.exists?(policy.id)).to be(false)
    end

    it 'does not expose policies from other accounts' do
      other = create(:agent_capacity_policy)
      get "#{base_url}/#{other.id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'users' do
    let(:policy) { create(:agent_capacity_policy, account: account) }

    it 'adds, lists and removes an agent' do
      post "#{base_url}/#{policy.id}/users", params: { user_id: agent.id, capacity: 20 },
                                             headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      expect(response.parsed_body['id']).to eq(agent.id)

      get "#{base_url}/#{policy.id}/users", headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body.pluck('id')).to eq([agent.id])

      delete "#{base_url}/#{policy.id}/users/#{agent.id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      expect(account.account_users.find_by(user: agent).agent_capacity_policy_id).to be_nil
    end

    it 'does not add users from another account' do
      outsider = create(:user)
      post "#{base_url}/#{policy.id}/users", params: { user_id: outsider.id }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end
  end

  describe 'inbox limits' do
    let(:policy) { create(:agent_capacity_policy, account: account) }
    let(:inbox) { create(:inbox, account: account) }

    it 'creates, updates and deletes a limit' do
      post "#{base_url}/#{policy.id}/inbox_limits", params: { inbox_id: inbox.id, conversation_limit: 4 },
                                                    headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      limit_id = response.parsed_body['id']
      expect(response.parsed_body).to include('agent_capacity_policy_id' => policy.id, 'inbox_id' => inbox.id, 'conversation_limit' => 4)

      put "#{base_url}/#{policy.id}/inbox_limits/#{limit_id}", params: { conversation_limit: 9 },
                                                               headers: admin.create_new_auth_token, as: :json
      expect(response.parsed_body['conversation_limit']).to eq(9)

      delete "#{base_url}/#{policy.id}/inbox_limits/#{limit_id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:success)
      expect(InboxCapacityLimit.exists?(limit_id)).to be(false)
    end

    it 'rejects a duplicated inbox and invalid limits' do
      create(:inbox_capacity_limit, agent_capacity_policy: policy, inbox: inbox)
      post "#{base_url}/#{policy.id}/inbox_limits", params: { inbox_id: inbox.id, conversation_limit: 3 },
                                                    headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)

      other_inbox = create(:inbox, account: account)
      post "#{base_url}/#{policy.id}/inbox_limits", params: { inbox_id: other_inbox.id, conversation_limit: 0 },
                                                    headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'does not accept inboxes from another account' do
      post "#{base_url}/#{policy.id}/inbox_limits", params: { inbox_id: create(:inbox).id, conversation_limit: 3 },
                                                    headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end
  end
end
