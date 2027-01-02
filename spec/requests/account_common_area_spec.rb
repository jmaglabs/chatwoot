require 'rails_helper'

# What the whole company uses opens from any system: the Cérebro, the AI of the account, the Equipe de IA,
# the people and the settings of the company. The permission of each part decides who gets in, and what
# is of the Chat stays closed to who does not have it. Which endpoints are common is listed in
# spec/requests/account_systems_spec.rb.
RSpec.describe 'Common area of the account', type: :request do
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:team) { create(:team, account: account) }
  # People without the Chat: the fixed Agent role, and roles that manage the AI and the teams.
  let(:social_agent) { person(%w[social]) }
  let(:social_ai_manager) { person(%w[social], 'ai_agent_manage') }
  let(:social_team_manager) { person(%w[social], 'team_manage') }
  let(:chat_agent) { person(%w[chat]) }

  def person(systems, *permissions)
    create(:user, account: account, role: :agent).tap do |user|
      role = create(:custom_role, account: account, permissions: ['conversation_participating_manage', *permissions]) if permissions.any?
      user.account_users.find_by(account: account).update!(systems: systems, custom_role: role)
    end
  end

  def api(verb, path, user:, **params)
    options = { params: params, headers: user.create_new_auth_token, as: (:json unless verb == :get) }
    public_send(verb, "/api/v1/accounts/#{account.id}/#{path}", **options)
    response
  end

  # The answer of each request, by its name.
  def statuses(user, requests)
    requests.to_h { |verb, path| ["#{verb} #{path}", api(verb, path, user: user).status] }
  end

  def all_with(status, requests)
    requests.to_h { |verb, path| ["#{verb} #{path}", status] }
  end

  describe 'the Cérebro' do
    let(:pages) do
      [[:get, 'crm/knowledge_items'], [:get, 'crm/knowledge_files'], [:get, 'crm/company_memories'], [:get, 'crm/knowledge_suggestions']]
    end

    it 'opens to who manages the AI, without the Chat' do
      expect(statuses(social_ai_manager, pages)).to eq(all_with(200, pages))

      expect { api(:post, 'crm/knowledge_items', user: social_ai_manager, title: '[TESTE] Trocas', content: 'Até 30 dias.') }
        .to change(CrmKnowledgeItem.where(account: account), :count).by(1)
      expect { api(:post, 'crm/company_memories', user: social_ai_manager, content: '[TESTE] Atendemos até as 18h.') }
        .to change(CrmCompanyMemory.where(account: account), :count).by(1)
    end

    it 'stays closed to who does not manage the AI, in any system' do
      [social_agent, social_team_manager, chat_agent].each do |user|
        expect(statuses(user, pages)).to eq(all_with(401, pages))
      end
      expect { api(:post, 'crm/knowledge_items', user: social_agent, title: '[TESTE] Trocas', content: 'Até 30 dias.') }
        .not_to change(CrmKnowledgeItem, :count)
    end
  end

  describe 'the AI of the account' do
    let(:admin_only) do
      [[:put, 'crm/ai_settings'], [:post, 'crm/ai_settings/use_account_ai'], [:post, 'crm/ai_provider_keys'], [:post, 'crm/ai_voice_keys'],
       [:put, 'crm/ai_web_search_keys/serper'], [:get, 'crm/ai_usages'], [:get, 'crm/ai_budget_alerts'], [:get, 'crm/ai_budget_alerts/summary']]
    end

    before { create(:crm_ai_agent, account: account, name: 'Atendente [TESTE]') }

    it 'shows its summary to who manages the AI, and who uses each AI only to who has the Chat' do
      expect(api(:get, 'crm/ai_settings', user: social_ai_manager)).to have_http_status(:ok)
      expect(response.parsed_body['provider_status']['providers'].pluck('id')).to include('openai')
      expect(response.parsed_body['account_ai']).to include('used_by' => [], 'others' => [])
      expect(response.body).not_to include('Atendente [TESTE]')

      expect(api(:get, 'crm/ai_settings', user: person(%w[chat social], 'ai_agent_manage')).body).to include('Atendente [TESTE]')
    end

    it 'lists the models to who manages the AI' do
      allow(Crm::Ai::OpenrouterCatalog).to receive(:models).and_return([])

      expect(api(:get, 'crm/ai_models', user: social_ai_manager, provider: 'openrouter')).to have_http_status(:ok)
      expect(api(:get, 'crm/ai_models', user: social_agent, provider: 'openrouter')).to have_http_status(:unauthorized)
    end

    it 'keeps the keys, the spending limit and the usage with administrators' do
      expect(statuses(social_ai_manager, admin_only)).to eq(all_with(401, admin_only))
      expect(statuses(social_agent, [[:get, 'crm/ai_settings'], *admin_only])).to eq(all_with(401, [[:get, 'crm/ai_settings'], *admin_only]))
      expect(CrmAiProviderKey.count).to eq(0)

      expect(statuses(admin, [[:get, 'crm/ai_settings'], [:get, 'crm/ai_usages'], [:get, 'crm/ai_budget_alerts']]).values).to eq([200, 200, 200])
    end
  end

  describe 'the Equipe de IA' do
    it 'shows to who manages the AI, without the Chat, only the agents that work for every system' do
      expect(api(:get, 'crm/ai_team_agents', user: social_ai_manager)).to have_http_status(:ok)
      expect(response.parsed_body['payload'].pluck('kind')).to eq(%w[trainer curator auditor])
      expect(response.parsed_body['payload'].pluck('allowed')).to eq([false, false, false])

      expect(api(:get, 'crm/ai_team_activities', user: social_ai_manager)).to have_http_status(:ok)
    end

    it 'counts on the card of the Curador what the Cérebro lists to the person' do
      create(:crm_knowledge_suggestion, account: account)
      create(:crm_knowledge_suggestion, :company_memory, account: account)
      create(:crm_knowledge_suggestion, :canned_response, account: account)
      waiting = lambda do |user|
        card = api(:get, 'crm/ai_team_agents', user: user).parsed_body['payload'].find { |agent| agent['kind'] == 'curator' }
        [card['learning']['pending'], api(:get, 'crm/knowledge_suggestions', user: user).parsed_body['payload'].size]
      end

      expect(waiting.call(social_ai_manager)).to eq([2, 2])
      expect(waiting.call(person(%w[chat social], 'ai_agent_manage'))).to eq([3, 3])
    end

    it 'leaves the agents of the Chat as they are for who is not in it' do
      expect(api(:patch, 'crm/ai_team_agents/analyst', user: social_ai_manager, enabled: false)).to have_http_status(:unauthorized)
      expect(api(:patch, 'crm/ai_team_agents/curator', user: social_ai_manager, enabled: false)).to have_http_status(:unauthorized)
      expect(CrmAiTeamAgent.count).to eq(0)

      expect(api(:patch, 'crm/ai_team_agents/analyst', user: person(%w[chat], 'ai_agent_manage'), enabled: false)).to have_http_status(:ok)
    end

    it 'lists the agents to everyone in the Chat, and outside it only to who manages the AI' do
      expect(api(:get, 'crm/ai_team_agents', user: chat_agent).parsed_body['payload'].pluck('kind')).to eq(CrmAiTeamAgent::KINDS)
      expect(api(:get, 'crm/ai_team_agents', user: social_agent)).to have_http_status(:unauthorized)
      expect(api(:get, 'crm/ai_team_agents', user: social_team_manager)).to have_http_status(:unauthorized)
    end

    it 'keeps the Central de IA, its routines and the voice in the Chat' do
      requests = [[:get, 'crm/ai_team_threads'], [:post, 'crm/ai_team_threads'], [:get, 'crm/ai_team_schedules'], [:get, 'crm/ai_voice_talk']]

      expect(statuses(social_ai_manager, requests)).to eq(all_with(403, requests))
      expect(response.parsed_body['code']).to eq('system_not_allowed')
    end
  end

  describe 'the agent of the comments' do
    # The AI is always simulated.
    let(:main) { Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna', key: nil) }
    let(:client) { instance_double(Crm::Ai::Client, blocked_reason: nil, provider: main) }

    before { allow(Crm::Ai::Client).to receive(:new).and_return(client) }

    it 'asks for the social media, and for who manages the AI' do
      expect(api(:get, 'crm/comment_agent', user: social_ai_manager)).to have_http_status(:ok)
      expect(api(:get, 'crm/comment_agent', user: social_agent)).to have_http_status(:unauthorized)

      expect(api(:get, 'crm/comment_agent', user: person(%w[chat], 'ai_agent_manage'))).to have_http_status(:forbidden)
      expect(response.parsed_body).to include('code' => 'system_not_allowed', 'error' => a_string_including('Social media'))
      expect(api(:put, 'crm/comment_agent', user: person(%w[chat], 'ai_agent_manage'), enabled: true)).to have_http_status(:forbidden)
      expect(InstagramCommentAgent.count).to eq(0)
    end
  end

  describe 'the people and the teams' do
    let(:pages) { [[:get, 'agents'], [:get, 'teams'], [:get, "teams/#{team.id}"], [:get, "teams/#{team.id}/team_members"]] }

    it 'open to who manages the teams, without the Chat' do
      expect(statuses(social_team_manager, pages)).to eq(all_with(200, pages))

      expect { api(:post, 'teams', user: social_team_manager, name: 'teste-redes') }.to change(account.teams, :count).by(1)
      expect { api(:post, "teams/#{team.id}/team_members", user: social_team_manager, user_ids: [social_agent.id]) }
        .to change(team.team_members, :count).by(1)
    end

    it 'stay closed to the others without the Chat, and open to everyone in it' do
      [social_agent, social_ai_manager].each do |user|
        expect(statuses(user, pages)).to eq(all_with(401, pages))
      end

      expect(statuses(chat_agent, pages)).to eq(all_with(200, pages))
      expect(api(:post, 'teams', user: chat_agent, name: 'teste-chat')).to have_http_status(:unauthorized)
    end

    it 'keep the access of each person and the roles with administrators' do
      requests = [[:post, 'agents'], [:patch, "agents/#{social_agent.id}"], [:delete, "agents/#{social_agent.id}"], [:get, 'custom_roles'],
                  [:post, 'custom_roles']]

      expect(statuses(social_team_manager, requests)).to eq(all_with(401, requests))
      expect(social_agent.account_users.find_by(account: account).systems).to eq(%w[social])
      expect(api(:get, 'custom_roles', user: admin)).to have_http_status(:ok)
    end
  end

  describe 'the settings of the company' do
    let(:inbox) { create(:inbox, account: account) }
    let(:requests) do
      [[:get, 'webhooks'], [:post, 'webhooks'], [:get, 'activity_log'], [:get, 'lgpd/retention'], [:get, 'lgpd/requests'],
       [:get, 'lgpd/anonymizations'], [:post, 'inboxes'], [:patch, "inboxes/#{inbox.id}"], [:delete, "inboxes/#{inbox.id}"],
       [:post, 'callbacks/facebook_pages'], [:post, 'callbacks/register_facebook_page'], [:post, 'instagram/authorization'],
       [:post, 'instagram/accounts'], [:post, 'instagram/connections']]
    end

    it 'are refused by the role of the person, not by the system' do
      manager = person(%w[social], *CustomRole::MANAGE_PERMISSIONS)
      create(:inbox_member, inbox: inbox, user: manager)

      expect(statuses(manager, requests)).to eq(all_with(401, requests))
      expect(Inbox.where(id: inbox.id)).to exist
    end

    it 'open to an administrator' do
      pages = requests.select { |request| request.first == :get }

      expect(statuses(admin, pages)).to eq(all_with(200, pages))
    end
  end

  describe 'what is of the Chat' do
    let(:inbox) { create(:inbox, account: account) }
    let(:requests) do
      [[:get, 'crm/ai_agents'], [:get, 'crm/ai_routers'], [:get, 'crm/ai_tools'], [:get, 'crm/ai_routines'], [:get, 'crm/knowledge_learning'],
       [:get, 'crm/meta_connection'], [:get, 'crm/google_connection'], [:get, 'canned_responses'], [:get, 'labels'], [:get, 'macros'],
       [:get, 'automation_rules'], [:get, 'agent_bots'], [:get, 'dashboard_apps'], [:get, 'integrations/apps'], [:get, 'audit_logs'],
       [:get, "inbox_members/#{inbox.id}"], [:get, "inboxes/#{inbox.id}/agent_bot"], [:get, 'conversations'], [:get, 'contacts']]
    end

    it 'stays closed to who does not have it, whatever the role manages' do
      manager = person(%w[social], *CustomRole::MANAGE_PERMISSIONS, 'contact_view', 'report_manage')

      expect(statuses(manager, requests)).to eq(all_with(403, requests))
      expect(response.parsed_body).to eq('error' => 'You do not have access to the Chat system in this account.', 'code' => 'system_not_allowed')
    end
  end
end
