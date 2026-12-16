require 'rails_helper'

RSpec.describe 'Conversation follow-up runs API', type: :request do
  include_context 'with crm funnel users'

  let(:conversation) { create(:conversation, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/crm_followup_runs" }
  let!(:flow) { create(:crm_followup_flow, :active, account: account, name: 'Retomar contato') }

  before do
    create(:inbox_member, user: member, inbox: conversation.inbox)
    allow(Crm::Outbound).to receive(:cancel)
  end

  describe 'GET index' do
    it 'lists the runs of the conversation and the active flows' do
      create(:crm_followup_flow, account: account, name: 'Desligado')
      create(:crm_followup_flow, :active, name: 'Outra conta')
      run = create(:crm_followup_run, flow: flow, conversation: conversation, status: :waiting, wake_at: 1.day.from_now)
      create(:crm_followup_run, flow: flow)

      get path, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['payload'].pluck('id')).to eq([run.id])
      expect(body['payload'].first).to include('flow_name' => 'Retomar contato', 'status' => 'waiting', 'current_step_type' => 'wait')
      expect(body['flows']).to eq([{ 'id' => flow.id, 'name' => 'Retomar contato', 'trigger_type' => 'manual' }])
    end

    it 'is refused to agents without access to the conversation' do
      get path, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns 404 for unknown conversations and refuses other accounts' do
      other = create(:conversation)

      get "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id + 1000}/crm_followup_runs",
          headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)

      get "/api/v1/accounts/#{other.account_id}/conversations/#{other.display_id}/crm_followup_runs",
          headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST create' do
    it 'lets an agent start an active flow' do
      post path, params: { flow_id: flow.id }, headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:created)
      run = CrmFollowupRun.find(response.parsed_body['id'])
      expect(run).to have_attributes(conversation_id: conversation.id, started_by_id: member.id, start_reason: 'manual')
      expect(response.parsed_body['started_by']).to eq('id' => member.id, 'name' => member.name)
    end

    it 'refuses inactive flows, a second run and flows of other accounts' do
      inactive = create(:crm_followup_flow, account: account)
      post path, params: { flow_id: inactive.id }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_followups.errors.flow_inactive'))

      post path, params: { flow_id: flow.id }, headers: admin.create_new_auth_token, as: :json
      post path, params: { flow_id: flow.id }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_followups.errors.already_running'))

      post path, params: { flow_id: create(:crm_followup_flow, :active).id }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
      expect(CrmFollowupRun.count).to eq(1)
    end
  end

  describe 'POST cancel' do
    let!(:run) { create(:crm_followup_run, flow: flow, conversation: conversation, status: :waiting, wake_at: 1.day.from_now) }

    it 'cancels the run and its queued messages' do
      post "#{path}/#{run.id}/cancel", headers: member.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('status' => 'cancelled', 'end_reason' => 'cancelled_by_agent')
      expect(Crm::Outbound).to have_received(:cancel).with(source_type: 'followup', source_id: run.id)

      post "#{path}/#{run.id}/cancel", headers: member.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
    end

    it 'returns 404 for runs of other conversations' do
      other_run = create(:crm_followup_run, flow: flow)

      post "#{path}/#{other_run.id}/cancel", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(other_run.reload.status).to eq('running')
    end
  end
end
