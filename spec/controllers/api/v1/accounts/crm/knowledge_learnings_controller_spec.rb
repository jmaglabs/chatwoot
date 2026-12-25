require 'rails_helper'

RSpec.describe 'CRM knowledge learning API', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/knowledge_learning" }
  let!(:setting) do
    create(:crm_ai_setting, :active, account: account, self_learning_enabled: true, self_learning_confirm_cents: 100)
  end

  before do
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(nil)
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(0.5)
  end

  it 'estimates a reading of the period and inbox' do
    learning_conversation(account, at: 1.day.ago, inbox: inbox)
    learning_conversation(account, at: 60.days.ago, inbox: inbox)

    get path, params: { period: '7', inbox_id: inbox.id }, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body).to include('count' => 1, 'available' => 1, 'total_cents' => 0.5, 'needs_confirmation' => false,
                                            'enabled' => true, 'running' => false, 'queue_full' => false, 'limit' => 500)

    get path, params: { period: 'all' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(2)

    get path, params: { inbox_id: 0 }, headers: admin.create_new_auth_token
    expect(response.parsed_body).to eq('error' => 'inbox_not_found')
  end

  it 'starts a reading and logs who asked, once at a time' do
    conversation = learning_conversation(account, at: 1.day.ago, inbox: inbox)

    expect { post path, params: { period: '7' }, headers: admin.create_new_auth_token, as: :json }
      .to have_enqueued_job(Crm::Ai::SelfLearningRequestJob)

    expect(response).to have_http_status(:ok)
    run = CrmAiBackgroundRun.last
    expect(response.parsed_body).to include('queued' => 1, 'run_id' => run.id)
    expect(enqueued_jobs.last['arguments'].last).to eq([conversation.id])
    expect(CrmAiTeamActivity.last).to have_attributes(agent_kind: 'curator', user_id: admin.id)

    post path, params: { period: '7' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:conflict)
    expect(response.parsed_body).to include('error' => 'running', 'running' => true)
  end

  it 'needs a confirmation above the amount the account chose' do
    3.times { learning_conversation(account, at: 1.day.ago, inbox: inbox) }
    setting.update!(self_learning_confirm_cents: 1)

    post path, params: { period: '7' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body).to include('error' => 'confirmation_required', 'needs_confirmation' => true)

    post path, params: { period: '7', confirmed: true }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['queued']).to eq(3)
  end

  it 'refuses to start when off, with nothing new, with a full queue or the AI blocked' do
    post path, params: { period: '7' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('nothing_new')

    learning_conversation(account, at: 1.day.ago, inbox: inbox)
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(:over_budget)
    post path, params: { period: '7' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('error' => 'over_budget', 'blocked_reason' => 'over_budget')

    allow(CrmKnowledgeSuggestion).to receive(:queue_full?).and_return(true)
    post path, params: { period: '7' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('queue_full')

    setting.update!(self_learning_enabled: false)
    post path, params: { period: '7' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('off')
    expect(CrmAiBackgroundRun.count).to eq(0)
  end

  it 'is for administrators only' do
    get path, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    post path, params: { period: '7' }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end
end
