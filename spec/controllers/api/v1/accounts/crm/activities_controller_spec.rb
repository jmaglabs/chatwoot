require 'rails_helper'

RSpec.describe 'Api::V1::Accounts::Crm::Activities', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Ana') }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/activities" }

  describe 'GET /crm/activities' do
    it 'needs a signed in user' do
      get path

      expect(response).to have_http_status(:unauthorized)
    end

    it 'is not for agents' do
      get path, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'is not for people of another account' do
      outsider = create(:user, account: create(:account), role: :administrator)

      get path, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'lists the activities of the account for administrators' do
      contact = create(:contact, account: account, name: 'Bia')
      CrmLeadMark.mark_manually!(contact, admin)
      create(:crm_ai_handoff)

      get path, headers: admin.create_new_auth_token, params: { group: 'leads' }, as: :json

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['meta']).to include('group' => 'leads', 'page' => 1, 'has_more' => false)
      expect(body['payload'].size).to eq(1)
      expect(body['payload'].first).to include('kind' => 'lead_marked', 'group' => 'leads', 'actor_id' => admin.id, 'actor_name' => 'Ana')
      expect(body['payload'].first['data']).to include('contact_id' => contact.id, 'contact_name' => 'Bia', 'origin' => 'manual')
    end

    it 'keeps the page inside the limits' do
      get path, headers: admin.create_new_auth_token, params: { page: 999 }, as: :json

      expect(response.parsed_body['meta']['page']).to eq(Crm::ActivityFeed::MAX_PAGE)
    end
  end
end
