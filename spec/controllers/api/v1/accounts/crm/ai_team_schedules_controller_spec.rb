require 'rails_helper'

RSpec.describe 'CRM AI team schedules API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_team_schedules" }

  it 'schedules a daily question in a chat of the person, then turns it off and removes it' do
    thread = CrmAiTeamThread.create!(account: account, user: admin)

    post path, params: { agent_kind: 'analyst', prompt: 'Resumo de ontem', hour: 8, thread_id: thread.id },
               headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    schedule = CrmAiTeamSchedule.last
    expect(schedule).to have_attributes(user_id: admin.id, thread_id: thread.id, hour: 8, enabled: true)

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([schedule.id])

    patch "#{path}/#{schedule.id}", params: { enabled: false }, headers: admin.create_new_auth_token, as: :json
    expect(schedule.reload.enabled).to be(false)

    delete "#{path}/#{schedule.id}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:no_content)
    expect(CrmAiTeamSchedule.count).to eq(0)
  end

  it 'refuses an agent the person may not ask and the schedules of others' do
    post path, params: { agent_kind: 'analyst', prompt: 'Resumo' }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)

    schedule = CrmAiTeamSchedule.create!(account: account, user: admin, agent_kind: 'analyst', prompt: 'Resumo')
    delete "#{path}/#{schedule.id}", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:not_found)
  end

  it 'never schedules the Auditor, which is not asked in the Central' do
    post path, params: { agent_kind: 'auditor', prompt: 'Avalie ontem' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body['message']).to include('Auditor')
    expect(CrmAiTeamSchedule.count).to eq(0)
  end

  it 'schedules the Treinador, part of the Curador, Auditor e Treinador, for administrators only' do
    post path, params: { agent_kind: 'trainer', prompt: 'O que os clientes mais perguntam?' }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:forbidden)

    post path, params: { agent_kind: 'trainer', prompt: 'O que os clientes mais perguntam?' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(CrmAiTeamSchedule.last).to have_attributes(agent_kind: 'trainer', user_id: admin.id)
  end

  it 'limits the schedules of each person' do
    CrmAiTeamSchedule::MAX_PER_USER.times { |i| CrmAiTeamSchedule.create!(account: account, user: admin, agent_kind: 'analyst', prompt: "P#{i}") }

    post path, params: { agent_kind: 'analyst', prompt: 'Mais um' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unprocessable_content)
  end
end
