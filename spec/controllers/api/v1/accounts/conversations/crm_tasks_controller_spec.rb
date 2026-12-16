require 'rails_helper'

RSpec.describe 'Conversation CRM tasks API', type: :request do
  include_context 'with crm funnel users'

  let(:conversation) { create(:conversation, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/crm_tasks" }
  let!(:hidden_funnel) { create(:crm_funnel, :with_stages, account: account, name: 'Somente admins') }

  before do
    create(:inbox_member, user: member, inbox: conversation.inbox)
    create(:inbox_member, user: outsider, inbox: conversation.inbox)
  end

  describe 'GET crm_tasks' do
    before do
      create(:crm_task, funnel: funnel, stage: funnel.stages.second, conversation: conversation)
      create(:crm_task, funnel: hidden_funnel, stage: hidden_funnel.stages.first, conversation: conversation)
    end

    it 'lists the cards and funnels an admin can see' do
      get path, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['payload'].map { |task| task.dig('funnel', 'id') }).to contain_exactly(funnel.id, hidden_funnel.id)
      expect(body['funnels'].pluck('id')).to contain_exactly(funnel.id, hidden_funnel.id)
    end

    it 'lists only the funnels of a member agent' do
      get path, headers: member.create_new_auth_token, as: :json

      body = response.parsed_body
      expect(body['payload'].size).to eq(1)
      expect(body['payload'].first).to include('funnel' => { 'id' => funnel.id, 'name' => funnel.name })
      expect(body['payload'].first['stage']).to include('id' => funnel.stages.second.id, 'name' => 'Em andamento')
      expect(body['funnels'].first['stages'].size).to eq(4)
    end

    it 'shows nothing to agents outside every funnel' do
      get path, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('payload' => [], 'funnels' => [])
    end

    it 'is refused for other accounts and anonymous users' do
      get path, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      get path
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST crm_tasks' do
    it 'adds the conversation to a funnel stage' do
      conversation.contact.update!(name: 'Carlos Lima')

      post path, params: { funnel_id: funnel.id, stage_id: funnel.stages.second.id }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      task = CrmTask.find(response.parsed_body['id'])
      expect(task).to have_attributes(title: 'Carlos Lima', conversation: conversation, contact: conversation.contact,
                                      stage: funnel.stages.second, created_by: member)
    end

    it 'allows one card per funnel' do
      create(:crm_task, funnel: funnel, stage: funnel.stages.first, conversation: conversation)

      post path, params: { funnel_id: funnel.id, stage_id: funnel.stages.first.id }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_funnels.errors.conversation_taken'))
    end

    it 'is not allowed in funnels the agent does not belong to' do
      post path, params: { funnel_id: hidden_funnel.id, stage_id: hidden_funnel.stages.first.id }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(CrmTask.count).to eq(0)
    end

    it 'rejects a stage from another funnel' do
      post path, params: { funnel_id: funnel.id, stage_id: hidden_funnel.stages.first.id }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'is refused for other accounts and anonymous users' do
      post path, params: { funnel_id: funnel.id, stage_id: funnel.stages.first.id }, headers: other_admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      post path, params: { funnel_id: funnel.id, stage_id: funnel.stages.first.id }, as: :json
      expect(response).to have_http_status(:unauthorized)
      expect(CrmTask.count).to eq(0)
    end
  end
end
