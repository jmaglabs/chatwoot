require 'rails_helper'

RSpec.describe 'Inbox AI agents API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let!(:agent) { create(:crm_ai_agent, account: account, name: 'Luna') }
  let(:other_account) { create(:account) }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/ai_agents" }

  def change(user: admin, to: url, **params)
    patch to, params: params, headers: user.create_new_auth_token, as: :json
  end

  def linked_ids
    CrmAiAgentInbox.where(inbox_id: inbox.id).order(:crm_ai_agent_id).pluck(:crm_ai_agent_id)
  end

  it 'shows the reply limit and the agents of the account, linked or not' do
    create(:crm_ai_agent, account: other_account)
    create(:crm_ai_agent, account: account, name: 'Caixa', enabled: false).crm_ai_agent_inboxes.create!(inbox: inbox)

    get url, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload']['reply_limit']).to eq(20)
    expect(response.parsed_body['payload']['agents'].map { |item| item.slice('name', 'role', 'enabled', 'linked') })
      .to eq([{ 'name' => 'Caixa', 'role' => 'specialist', 'enabled' => false, 'linked' => true },
              { 'name' => 'Luna', 'role' => 'specialist', 'enabled' => true, 'linked' => false }])
  end

  it 'links and unlinks only what came, without touching the other agents' do
    other = create(:crm_ai_agent, account: account)
    other.crm_ai_agent_inboxes.create!(inbox: inbox)

    change(add_agent_ids: [agent.id])
    expect(response).to have_http_status(:ok)
    expect(linked_ids).to eq([agent.id, other.id])

    change(add_agent_ids: [agent.id], remove_agent_ids: [other.id])
    expect(response).to have_http_status(:ok)
    expect(linked_ids).to eq([agent.id])
    expect(inbox.reload.ai_reply_limit).to eq(20)
  end

  it 'changes the reply limit, from 1 to 200' do
    change(reply_limit: 7)
    expect(response.parsed_body['payload']).to include('reply_limit' => 7)
    expect(inbox.reload.ai_reply_limit).to eq(7)

    [0, 201, 1.5, 'abc', nil].each do |value|
      change(reply_limit: value)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.reply_limit_invalid'))
    end
    expect(inbox.reload.ai_reply_limit).to eq(7)
  end

  it 'saves everything or nothing' do
    change(add_agent_ids: [agent.id], reply_limit: 500)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(linked_ids).to be_empty
  end

  it 'keeps one triage agent per inbox and lets one take the place of the other' do
    first, second = Array.new(2) { create(:crm_ai_agent, account: account, role: 'triage') }
    change(add_agent_ids: [first.id])

    change(add_agent_ids: [second.id])
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.triage_taken'))

    change(add_agent_ids: [second.id], remove_agent_ids: [first.id])
    expect(linked_ids).to eq([second.id])
  end

  it 'refuses an inbox that uses an external bot' do
    AgentBotInbox.create!(inbox: inbox, agent_bot: create(:agent_bot, account: account))

    change(add_agent_ids: [agent.id])

    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to include('Agent Bot')
  end

  it 'keeps in the audit log who linked, unlinked and changed the limit' do
    change(add_agent_ids: [agent.id])
    change(remove_agent_ids: [agent.id], reply_limit: 9)

    link = { 'crm_ai_agent_id' => agent.id, 'inbox_id' => inbox.id }
    audits = account.associated_audits.where(auditable_type: 'CrmAiAgentInbox').order(:id)
    expect(audits.map { |audit| [audit.action, audit.user_id, audit.audited_changes] })
      .to eq([['create', admin.id, link], ['destroy', admin.id, link]])
    expect(account.associated_audits.where(auditable: inbox, action: 'update').last)
      .to have_attributes(user_id: admin.id, audited_changes: { 'ai_reply_limit' => [20, 9] })

    get "/api/v1/accounts/#{account.id}/audit_logs", params: { types: ['CrmAiAgentInbox'] }, headers: admin.create_new_auth_token
    expect(response.parsed_body['audit_logs'].pluck('action')).to eq(%w[destroy create])
  end

  it 'keeps accounts apart and is only for administrators' do
    foreign = create(:crm_ai_agent, account: other_account)
    change(add_agent_ids: [foreign.id])
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.agent_gone'))

    create(:inbox_member, user: member, inbox: inbox)
    change(user: member, reply_limit: 5)
    expect(response).to have_http_status(:unauthorized)

    other_admin = create(:user, account: other_account, role: :administrator)
    change(user: other_admin, to: "/api/v1/accounts/#{other_account.id}/inboxes/#{inbox.id}/ai_agents", reply_limit: 5)
    expect(response).to have_http_status(:not_found)
    expect(inbox.reload.ai_reply_limit).to eq(20)
  end

  it 'is closed while the module is off in the account' do
    allow(AccountModules).to receive(:enabled?).and_call_original
    allow(AccountModules).to receive(:enabled?).with(account, 'ai_agents').and_return(false)

    change(reply_limit: 5)

    expect(response).not_to have_http_status(:ok)
    expect(inbox.reload.ai_reply_limit).to eq(20)
  end
end
