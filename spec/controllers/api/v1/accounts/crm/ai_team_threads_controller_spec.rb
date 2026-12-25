require 'rails_helper'

RSpec.describe 'CRM AI team threads API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_team_threads" }

  before do
    allow(Crm::AiTeam).to receive(:provider_for).and_return(nil) # no AI call: the Analista answers with the numbers
  end

  it 'opens a chat with the first question and answers it' do
    post path, params: { content: 'Quantas conversas hoje?' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['title']).to eq('Quantas conversas hoje?')
    expect(body['messages'].pluck('role')).to eq(%w[user assistant])
    expect(body['messages'].last).to include('agent_kind' => 'analyst', 'status' => 'blocked', 'error_code' => 'provider_missing')
    expect(body['messages'].last['actions'].pluck('type')).to eq(%w[link schedule])
  end

  it 'keeps asking in the same chat and lists only the chats of the person' do
    thread = CrmAiTeamThread.create!(account: account, user: admin)
    CrmAiTeamThread.create!(account: account, user: create(:user, account: account, role: :administrator))

    post "#{path}/#{thread.id}/ask", params: { content: 'e ontem?' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['messages'].first['content']).to eq('e ontem?')

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([thread.id])

    get "#{path}/#{thread.id}", headers: admin.create_new_auth_token
    expect(response.parsed_body['messages'].size).to eq(2)
  end

  it 'does not open the chat of someone else' do
    thread = CrmAiTeamThread.create!(account: account, user: admin)

    get "#{path}/#{thread.id}", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:not_found)

    post "#{path}/#{thread.id}/ask", params: { content: 'oi' }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'refuses a blank question' do
    thread = CrmAiTeamThread.create!(account: account, user: admin)

    post "#{path}/#{thread.id}/ask", params: { content: ' ' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_team.errors.question_blank'))
  end

  it 'answers an agent without permission for reports with the reason' do
    post path, params: { content: 'Quantas conversas hoje?' }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['messages'].last).to include('status' => 'blocked', 'error_code' => 'not_allowed')
  end

  it 'needs the AI agents module' do
    account.disable_features!('ai_agents')

    get path, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:forbidden)
  end

  it 'shows how far a reading of the Curador got' do
    thread = CrmAiTeamThread.create!(account: account, user: admin)
    run = create(:crm_ai_background_run, account: account, status: 'running', items_processed: 3, finished_at: nil,
                                         details: { 'on_demand' => 1, 'requested' => 10 })
    thread.messages.create!(account_id: account.id, role: 'assistant', agent_kind: 'curator', content: 'Comecei',
                            actions: [{ type: 'learning_run', run_id: run.id, state: 'running', label: 'Lendo' }])

    get "#{path}/#{thread.id}", headers: admin.create_new_auth_token
    expect(response.parsed_body['messages'].last['actions'].first).to include('state' => 'running', 'read' => 3, 'requested' => 10)

    run.update!(status: 'ok', finished_at: Time.current)
    get "#{path}/#{thread.id}", headers: admin.create_new_auth_token
    expect(response.parsed_body['messages'].last['actions'].first['state']).to eq('done')
  end
end
