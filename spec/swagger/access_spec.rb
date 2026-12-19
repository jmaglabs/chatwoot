require 'rails_helper'

# Calls every route of the API reference with each kind of token and compares the answer with what the page says.
# A new route with an id in its address needs a record in `records`: without it, the answer is 404 and says nothing.
RSpec.describe 'API reference access', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:agent_bot) { create(:agent_bot, account: account) }
  let(:inbox) { create(:channel_api, account: account).inbox }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: agent) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }
  let(:operations) do
    paths = ApiReference::Document.new(brand: 'Exemplo', base_url: 'https://exemplo.com.br').as_json['paths']
    paths.flat_map { |path, item| item.slice(*ApiReference::Document::METHODS).map { |verb, operation| [verb, path, operation] } }
  end

  # Path parameter, or the part of the address before `{id}`, => id of a record the agent can see.
  let(:records) { shared_records.merge(crm_records) }
  let(:shared_records) do
    { '{account_id}' => account.id, '{conversation_id}' => conversation.display_id, '{inbox_id}' => inbox.id, 'inboxes' => inbox.id,
      '{message_id}' => create(:message, account: account, conversation: conversation).id, 'contacts' => conversation.contact_id,
      '{team_id}' => create(:team, account: account).id, '{webhook_id}' => create(:webhook, account: account).id,
      '{custom_filter_id}' => create(:custom_filter, account: account, user: agent).id,
      '{hook_id}' => create(:integrations_hook, account: account).id, '{portal_slug}' => create(:portal, account: account).slug,
      'agent_bots' => agent_bot.id, 'agents' => create(:user, account: account).id, 'labels' => create(:label, account: account).id,
      'canned_responses' => create(:canned_response, account: account).id, 'automation_rules' => create(:automation_rule, account: account).id,
      'custom_attribute_definitions' => create(:custom_attribute_definition, account: account).id,
      'campaigns' => create(:campaign, account: account).reload.display_id,
      'data_exports' => create_data_export.id }
  end
  let(:crm_records) do
    flow = create(:crm_followup_flow, account: account)
    run = create(:crm_followup_run, flow: flow, conversation: conversation)
    { '{funnel_id}' => funnel.id, 'funnels' => funnel.id, 'stages' => funnel.stages.first.id,
      'tasks' => create(:crm_task, funnel: funnel).id, 'goals' => create(:crm_goal, account: account).id, 'followup_flows' => flow.id,
      'crm_followup_runs' => run.id, 'followup_runs' => run.id,
      'crm/campaigns' => create(:crm_campaign, account: account).id,
      'support_cases' => SupportCase.create!(conversation: conversation, title: 'Prazo', details: 'Confirmar o prazo').id }
  end
  # Enough for the routes that look for a record of the body before they answer.
  let(:body) do
    { inbox_id: inbox.id, user_ids: [agent.id], contact_id: conversation.contact_id, base_contact_id: conversation.contact_id,
      mergee_contact_id: create(:contact, account: account).id, template_id: 'quiet_customer' }
  end

  before do
    account.enable_features!(*AccountModules::DEFAULT_ON)
    create(:inbox_member, inbox: inbox, user: agent)
    create(:crm_funnel_member, funnel: funnel, user: agent)
    records
    body
  end

  def public_operations
    operations.select { |_, _, operation| operation['security'].blank? }
  end

  def platform_operations
    operations.select { |_, _, operation| accepts?(operation, 'platformApp') }
  end

  def user_operations
    operations - public_operations - platform_operations
  end

  def create_data_export
    export = DataExport.create!(account: account, initiated_by: admin, name: 'Contatos', data_type: 'contacts', status: :completed,
                                completed_at: 1.hour.ago, export_options: { columns: ['name'] })
    export.export_file.attach(io: StringIO.new('name'), filename: 'contatos.csv')
    export
  end

  def accepts?(operation, kind)
    Array(operation['security']).any? { |option| option.keys.first.start_with?(kind) }
  end

  def admin_only?(operation)
    operation['x-permission'] == 'administrator'
  end

  def address(path)
    parts = path.split('/')
    parts.each_with_index.map do |part, index|
      next part unless part.start_with?('{')

      records[part] || records[parts[(index - 2)..(index - 1)].join('/')] || records[parts[index - 1]] || 0
    end.join('/')
  end

  # One line per route with an answer that the block refuses. Nothing a call writes reaches the next one.
  def wrong_answers(list, token)
    list.filter_map do |verb, path, operation|
      ActiveRecord::Base.transaction(requires_new: true) do
        process(verb, address(path), params: body, headers: { 'api_access_token' => token }.compact, as: (:json unless verb == 'get'))
        raise ActiveRecord::Rollback
      end
      "#{verb.upcase} #{path}: #{response.status}" unless yield(response.status, operation)
    end
  end

  it 'refuses a call without a token in every route that is not public' do
    expect(wrong_answers(operations - public_operations, nil) { |status| status == 401 }).to eq([])
  end

  it 'lets an administrator use every route of an account' do
    own_filters = user_operations.select { |_, path, _| path.include?('{custom_filter_id}') }

    expect(wrong_answers(user_operations - own_filters, admin.access_token.token) { |status| [401, 403, 404].exclude?(status) }).to eq([])
  end

  it 'lets an agent use only the routes that do not say "administrator"' do
    wrong = wrong_answers(user_operations, agent.access_token.token) do |status, operation|
      admin_only?(operation) ? [401, 403].include?(status) : [401, 403, 404].exclude?(status)
    end

    expect(wrong).to eq([])
  end

  it 'refuses the routes of a module that is off in the account' do
    with_module = user_operations.select { |_, _, operation| operation['x-module'] }
    account.disable_features!(*with_module.map { |_, _, operation| operation['x-module'] }.uniq)

    expect(wrong_answers(with_module, admin.access_token.token) { |status| status == 403 }).to eq([])
  end

  it 'lets a robot use only the routes that say so' do
    create(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot)
    wrong = wrong_answers(user_operations, agent_bot.access_token.token) do |status, operation|
      accepts?(operation, 'agentBot') ? [401, 403].exclude?(status) : status == 401
    end

    expect(wrong).to eq([])
  end

  it 'lets only the token of a platform app use the routes of the installation' do
    expect(wrong_answers(platform_operations, admin.access_token.token) { |status| status == 401 }).to eq([])

    get '/platform/api/v1/agent_bots', headers: { 'api_access_token' => create(:platform_app).access_token.token }
    expect(response).to have_http_status(:ok)
  end
end
