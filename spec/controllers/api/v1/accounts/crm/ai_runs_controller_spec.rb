require 'rails_helper'

RSpec.describe 'CRM AI runs API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:other_admin) { create(:user, account: create(:account), role: :administrator) }
  let(:conversation) { create(:conversation, account: account) }
  let(:agent) { create(:crm_ai_agent, account: account, name: 'Luna') }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_runs" }

  def list(**params)
    get path, params: params, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:ok)
    response.parsed_body
  end

  it 'lists the runs of the account only, newest first, with the conversation and the agent' do
    older = create(:crm_ai_run, conversation: conversation, crm_ai_agent: agent, created_at: 1.hour.ago)
    latest = create(:crm_ai_run, conversation: conversation, outcome: 'handoff', problem: 'timeout',
                                 steps: [{ type: 'handoff', agent: 'Nina', reason: 'ai_unavailable' }])
    create(:crm_ai_run)

    body = list

    expect(body['payload'].pluck('id')).to eq([latest.id, older.id])
    expect(body['payload'].first).to include('outcome' => 'handoff', 'problem' => 'timeout', 'failed' => true, 'agent_name' => 'Nina',
                                             'reason' => 'ai_unavailable', 'conversation_id' => conversation.display_id,
                                             'contact_name' => conversation.contact.name, 'inbox_name' => conversation.inbox.name)
    expect(body['payload'].last).to include('agent_id' => agent.id, 'agent_name' => 'Luna', 'failed' => false, 'delivery' => nil)
    expect(body['payload'].first.keys).not_to include('steps')
    expect(body['meta']).to eq('current_page' => 1, 'next_page' => nil)
  end

  it 'filters by failure, agent and period' do
    failed = create(:crm_ai_run, conversation: conversation, crm_ai_agent: agent, outcome: 'not_sent', problem: 'timeout',
                                 created_at: 3.days.ago)
    recent = create(:crm_ai_run, conversation: conversation)

    expect(list(failures: true)['payload'].pluck('id')).to eq([failed.id])
    expect(list(agent_id: agent.id)['payload'].pluck('id')).to eq([failed.id])
    expect(list(days: 1)['payload'].pluck('id')).to eq([recent.id])
    expect(list(days: 5)['payload'].pluck('id')).to eq([recent.id, failed.id])
  end

  it 'pages 25 runs at a time' do
    create_list(:crm_ai_run, 26, conversation: conversation)

    body = list
    expect(body['payload'].size).to eq(25)
    expect(body['meta']['next_page']).to eq(2)
    expect(list(page: 2)['payload'].size).to eq(1)
  end

  it 'shows the trail of one run, never one of another account' do
    run = create(:crm_ai_run, conversation: conversation, steps: [{ type: 'reply', agent: 'Luna' }])

    get "#{path}/#{run.id}", headers: admin.create_new_auth_token
    expect(response.parsed_body['payload']).to include('id' => run.id, 'steps' => [{ 'type' => 'reply', 'agent' => 'Luna' }])

    get "#{path}/#{create(:crm_ai_run).id}", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)
  end

  it 'is for administrators of the account, with the module on' do
    get path, headers: member.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    get path, headers: other_admin.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    account.disable_features!('ai_agents')
    get path, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:forbidden)
  end
end
