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

  def routed_ids
    CrmAiRouterInbox.where(inbox_id: inbox.id).pluck(:crm_ai_router_id)
  end

  def payload
    response.parsed_body['payload']
  end

  it 'shows who answers, the reply limit and what can be chosen in the account' do
    create(:crm_ai_router, agent: create(:crm_ai_agent, account: other_account))
    cashier = create(:crm_ai_agent, account: account, name: 'Caixa', enabled: false, routing_description: 'Boletos')
    cashier.crm_ai_agent_inboxes.create!(inbox: inbox)
    router = create(:crm_ai_router, agent: agent, name: 'Recepção')

    get url, headers: admin.create_new_auth_token

    expect(payload).to eq(
      'reply_limit' => 20, 'answered_by' => { 'type' => 'agent', 'id' => cashier.id },
      'typing_indicator' => false, 'typing_indicator_supported' => false, 'typing_indicator_marks_read' => false,
      'agents' => [{ 'id' => cashier.id, 'name' => 'Caixa', 'routing_description' => 'Boletos', 'enabled' => false },
                   { 'id' => agent.id, 'name' => 'Luna', 'routing_description' => nil, 'enabled' => true }],
      'routers' => [{ 'id' => router.id, 'name' => 'Recepção', 'enabled' => false, 'agent_names' => ['Luna'] }]
    )
  end

  it 'has one agent or one router at a time, or nobody' do
    router = create(:crm_ai_router, agent: agent)
    other = create(:crm_ai_agent, account: account)
    other.crm_ai_agent_inboxes.create!(inbox: inbox)

    change(answered_by: { type: 'agent', id: agent.id })
    expect([payload['answered_by'], linked_ids, routed_ids]).to eq([{ 'type' => 'agent', 'id' => agent.id }, [agent.id], []])

    change(answered_by: { type: 'router', id: router.id })
    expect([payload['answered_by'], linked_ids, routed_ids]).to eq([{ 'type' => 'router', 'id' => router.id }, [], [router.id]])

    change(reply_limit: 5)
    expect([linked_ids, routed_ids]).to eq([[], [router.id]])

    change(answered_by: nil)
    expect([payload['answered_by'], linked_ids, routed_ids]).to eq([nil, [], []])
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
    change(answered_by: { type: 'agent', id: agent.id }, reply_limit: 500)

    expect(response).to have_http_status(:unprocessable_entity)
    expect(linked_ids).to be_empty
  end

  it 'refuses an inbox that uses an external bot' do
    AgentBotInbox.create!(inbox: inbox, agent_bot: create(:agent_bot, account: account))

    [{ type: 'agent', id: agent.id }, { type: 'router', id: create(:crm_ai_router, agent: agent).id }].each do |choice|
      change(answered_by: choice)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to include('Agent Bot')
    end
  end

  it 'keeps in the audit log who chose the agent or the router and changed the limit' do
    router = create(:crm_ai_router, agent: agent)
    change(answered_by: { type: 'agent', id: agent.id })
    change(answered_by: { type: 'router', id: router.id }, reply_limit: 9)

    audits = account.associated_audits.where(auditable_type: %w[CrmAiAgentInbox CrmAiRouterInbox]).order(:id)
    expect(audits.map { |audit| [audit.action, audit.user_id, audit.audited_changes.except('inbox_id')] })
      .to eq([['create', admin.id, { 'crm_ai_agent_id' => agent.id }], ['destroy', admin.id, { 'crm_ai_agent_id' => agent.id }],
              ['create', admin.id, { 'crm_ai_router_id' => router.id }]])
    expect(account.associated_audits.where(auditable: inbox, action: 'update').last)
      .to have_attributes(user_id: admin.id, audited_changes: { 'ai_reply_limit' => [20, 9] })

    get "/api/v1/accounts/#{account.id}/audit_logs", params: { types: ['CrmAiRouterInbox'] }, headers: admin.create_new_auth_token
    expect(response.parsed_body['audit_logs'].pluck('action')).to eq(%w[create])
  end

  it 'keeps accounts apart and is only for administrators' do
    foreign = create(:crm_ai_agent, account: other_account)
    foreign_router = create(:crm_ai_router, agent: foreign)
    [{ type: 'agent', id: foreign.id }, { type: 'router', id: foreign_router.id }, { type: 'person', id: 1 }, { id: [[1]] }, 'x'].each do |choice|
      change(answered_by: choice)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.agent_gone'))
    end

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

  describe '"typing…" for the customer' do
    it 'is off by default and turns on and off in WhatsApp Cloud API inboxes, which also mark as read' do
      cloud = create(:channel_whatsapp, provider: 'whatsapp_cloud', account: account, sync_templates: false,
                                        validate_provider_config: false).inbox
      cloud_url = "/api/v1/accounts/#{account.id}/inboxes/#{cloud.id}/ai_agents"

      get cloud_url, headers: admin.create_new_auth_token
      expect(payload.slice('typing_indicator', 'typing_indicator_supported', 'typing_indicator_marks_read'))
        .to eq('typing_indicator' => false, 'typing_indicator_supported' => true, 'typing_indicator_marks_read' => true)

      change(to: cloud_url, typing_indicator: true)
      expect([payload['typing_indicator'], cloud.reload.ai_typing_indicator]).to eq([true, true])

      change(to: cloud_url, typing_indicator: false)
      expect(cloud.reload.ai_typing_indicator).to be(false)
    end

    it 'works in WAHA inboxes, without marking as read' do
      waha = create_waha_channel(account: account).inbox

      change(to: "/api/v1/accounts/#{account.id}/inboxes/#{waha.id}/ai_agents", typing_indicator: true)

      expect(payload['typing_indicator']).to be(true)
      expect(payload['typing_indicator_marks_read']).to be(false)
    end

    it 'is refused in inboxes that cannot show it' do
      change(typing_indicator: true)

      expect(response).to have_http_status(:unprocessable_entity)
      expect(inbox.reload.ai_typing_indicator).to be(false)
    end

    it 'is changed only by administrators' do
      create(:inbox_member, inbox: inbox, user: member)

      change(user: member, typing_indicator: true)

      expect(response).to have_http_status(:unauthorized)
    end
  end
end
