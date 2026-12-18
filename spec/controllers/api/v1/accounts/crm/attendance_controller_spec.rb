require 'rails_helper'

RSpec.describe 'CRM attendance API', type: :request do
  let(:account) { create(:account) }
  let!(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:ai_inbox) { create(:inbox, account: account) }
  let(:people_inbox) { create(:inbox, account: account) }
  let!(:ai_agent) do
    create(:crm_ai_agent, account: account).tap { |item| item.crm_ai_agent_inboxes.create!(inbox: ai_inbox) }
  end
  let(:path) { "/api/v1/accounts/#{account.id}/crm/attendance" }

  include_context 'with CRM AI account key encryption'

  before do
    # The AI answers only with AI on and the account's own provider key.
    create(:crm_ai_setting, :active, :with_api_key, account: account)
    [ai_inbox, people_inbox].each do |inbox|
      create(:inbox_member, inbox: inbox, user: member)
      create(:inbox_member, inbox: inbox, user: colleague)
    end
  end

  # Chatwoot's auto-assignment (online people with capacity) picks this person.
  def auto_assign_to(user)
    service = instance_double(AutoAssignment::AgentAssignmentService, find_assignee: user)
    allow(AutoAssignment::AgentAssignmentService).to receive(:new).and_return(service)
  end

  def conversation_in(inbox, **attrs)
    create(:conversation, account: account, inbox: inbox, assignee: nil, status: :open, **attrs)
  end

  describe 'GET index' do
    let!(:waiting) { conversation_in(people_inbox, waiting_since: 2.hours.ago) }
    let!(:handed_off) do
      conversation_in(ai_inbox, waiting_since: 3.hours.ago).tap do |conversation|
        create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: ai_agent, reason: 'customer_asked')
      end
    end
    let!(:with_ai) { conversation_in(ai_inbox) }
    let!(:with_bot) { conversation_in(people_inbox, status: :pending) }
    let!(:mine) { conversation_in(people_inbox, assignee: member) }

    before do
      conversation_in(people_inbox, assignee: colleague)
      conversation_in(people_inbox, status: :resolved)
      create(:conversation, account: create(:account))
    end

    it 'splits the active conversations into queue, automatic and mine' do
      create(:message, conversation: waiting, account: account, inbox: people_inbox, message_type: :incoming, content: 'Primeira')
      create(:message, conversation: waiting, account: account, inbox: people_inbox, message_type: :incoming, content: 'Quero   um orçamento')
      create(:message, conversation: waiting, account: account, inbox: people_inbox, message_type: :outgoing, content: 'Resposta')

      get path, headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body['meta']).to include('tab' => 'queue', 'counts' => { 'queue' => 2, 'automatic' => 2, 'mine' => 1 })
      expect(body['payload'].pluck('id')).to eq([handed_off.display_id, waiting.display_id])
      expect(body['payload'].first['ai_paused_reason']).to eq('customer_asked')
      expect(body['payload'].last).to include('preview' => 'Quero um orçamento', 'ai_paused_reason' => nil)

      get path, params: { tab: 'automatic' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to contain_exactly(with_ai.display_id, with_bot.display_id)

      get path, params: { tab: 'mine' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to eq([mine.display_id])
    end

    it 'leaves an open conversation in the queue when an external bot holds the inbox' do
      opened = conversation_in(ai_inbox).tap { |conversation| conversation.update!(status: :open) }
      get path, params: { tab: 'automatic' }, headers: admin.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to include(opened.display_id)

      # Links made before the exclusive mode: the external bot wins, and it
      # only handles pending conversations.
      build(:agent_bot_inbox, inbox: ai_inbox, agent_bot: create(:agent_bot, account: account)).save!(validate: false)
      get path, headers: admin.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('id')).to include(opened.display_id)
      expect(response.parsed_body['payload'].pluck('id')).not_to include(with_ai.display_id)
    end

    it 'sends the AI inbox conversations to the queue while the AI cannot answer' do
      CrmAiProviderKey.find_by(account: account).destroy!
      pending_ai = conversation_in(ai_inbox, status: :pending)

      get path, headers: member.create_new_auth_token

      body = response.parsed_body
      expect(body['meta']['counts']).to eq('queue' => 4, 'automatic' => 1, 'mine' => 1)
      expect(body['payload'].pluck('id')).to include(with_ai.display_id, pending_ai.display_id)
      get path, params: { tab: 'automatic' }, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to eq([with_bot.display_id])
    end

    it 'checks the key by the agent that answers first in each inbox' do
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      other_inbox = create(:inbox, account: account)
      create(:crm_ai_agent, account: account, provider: 'anthropic', model: 'claude-haiku-4-5').crm_ai_agent_inboxes.create!(inbox: other_inbox)
      still_ai = conversation_in(other_inbox)
      CrmAiProviderKey.for(account, 'openai').destroy!

      get path, params: { tab: 'automatic' }, headers: admin.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('id')).to contain_exactly(with_bot.display_id, still_ai.display_id)
      get path, headers: admin.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to include(with_ai.display_id)
    end

    it 'leaves to people what an agent turned off would answer, even with its key saved' do
      jobs = [Crm::AiAgents::TurnedOffJob, Inboxes::ReleaseBotConversationsJob]
      perform_enqueued_jobs(only: jobs) { ai_agent.update!(enabled: false) }

      get path, params: { tab: 'automatic' }, headers: admin.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('id')).to contain_exactly(with_bot.display_id)
    end

    it 'shows the seller who owns each contact' do
      create(:crm_contact_owner, account: account, contact: waiting.contact, user: colleague)
      create(:crm_contact_owner, account: account, contact: handed_off.contact, user: outsider)
      AccountUser.find_by(account: account, user: outsider).destroy!

      get path, headers: member.create_new_auth_token

      rows = response.parsed_body['payload'].index_by { |row| row['id'] }
      expect(rows[waiting.display_id]).to include('contact_owner_id' => colleague.id, 'contact_owner_name' => colleague.name,
                                                  'contact_owned_by_me' => false)
      expect(rows[handed_off.display_id]).to include('contact_owner_id' => nil, 'contact_owner_name' => nil, 'contact_owned_by_me' => false)

      get path, headers: colleague.create_new_auth_token
      expect(response.parsed_body['payload'].find { |row| row['id'] == waiting.display_id }['contact_owned_by_me']).to be(true)
    end

    it 'shows agents only the inboxes they belong to' do
      get path, headers: outsider.create_new_auth_token

      expect(response.parsed_body['meta']['counts']).to eq('queue' => 0, 'automatic' => 0, 'mine' => 0)
      expect(response.parsed_body['payload']).to be_empty
    end

    it 'pages the list' do
      create_list(:conversation, 25, account: account, inbox: people_inbox, assignee: nil, status: :open)

      get path, params: { page: 2 }, headers: admin.create_new_auth_token

      expect(response.parsed_body['meta']).to include('page' => 2, 'per_page' => 25)
      expect(response.parsed_body['payload'].size).to eq(2)
    end

    it 'needs a signed-in user of the account' do
      get path
      expect(response).to have_http_status(:unauthorized)

      get path, headers: create(:user).create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST take' do
    let(:conversation) { conversation_in(ai_inbox, status: :pending) }

    it 'assigns the conversation to the person and pauses the AI' do
      alert = create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent: ai_agent)

      post "#{path}/#{conversation.display_id}/take", headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload']).to include('id' => conversation.display_id, 'assignee_name' => member.name, 'status' => 'open')
      expect(alert.reload).to have_attributes(status: 'acknowledged', acknowledged_by: member)
      expect(CrmAiHandoff.where(conversation: conversation).count).to eq(1)
    end

    it 'pauses the AI with a manual handoff when there was no alert' do
      post "#{path}/#{conversation.display_id}/take", headers: member.create_new_auth_token

      expect(CrmAiHandoff.find_by(conversation: conversation)).to have_attributes(reason: 'manual', status: 'acknowledged', acknowledged_by: member)
    end

    it 'does not take a conversation someone else has' do
      conversation.update!(assignee: colleague)

      post "#{path}/#{conversation.display_id}/take", headers: member.create_new_auth_token

      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq('already_taken')
      expect(conversation.reload.assignee).to eq(colleague)
      expect(CrmAiHandoff.where(conversation: conversation)).to be_empty
    end

    it 'hides conversations of other inboxes and accounts' do
      post "#{path}/#{conversation.display_id}/take", headers: outsider.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      other_admin = create(:user, account: create(:account), role: :administrator)
      post "/api/v1/accounts/#{other_admin.accounts.first.id}/crm/attendance/#{conversation.display_id}/take",
           headers: other_admin.create_new_auth_token
      expect(response).to have_http_status(:not_found)
      expect(conversation.reload.assignee).to be_nil
    end
  end

  describe 'POST transfer' do
    let(:conversation) { conversation_in(people_inbox, assignee: member) }
    let(:transfer_path) { "#{path}/#{conversation.display_id}/transfer" }

    it 'passes the conversation to another person with a private note' do
      post transfer_path, params: { assignee_id: colleague.id, note: ' Cliente quer desconto ' }, headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(conversation.reload.assignee).to eq(colleague)
      note = conversation.messages.where(private: true).last
      expect(note).to have_attributes(content: 'Cliente quer desconto', sender: member, message_type: 'outgoing')
    end

    it 'passes the conversation to a team, which sees it in the queue' do
      team = create(:team, account: account, allow_auto_assign: false)

      post transfer_path, params: { team_id: team.id }, headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(conversation.reload).to have_attributes(team: team, assignee: nil)
      expect(conversation.messages.where(private: true)).to be_empty
      get path, headers: colleague.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to include(conversation.display_id)
    end

    it 'never gives the conversation back to the person passing it to an auto-assigning team' do
      team = create(:team, account: account, allow_auto_assign: true)
      create(:team_member, team: team, user: member)
      auto_assign_to(member)

      post transfer_path, params: { team_id: team.id }, headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(conversation.reload).to have_attributes(team: team, assignee: nil)
      get path, headers: colleague.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to include(conversation.display_id)
    end

    it 'lets an auto-assigning team pick one of its people' do
      team = create(:team, account: account, allow_auto_assign: true)
      create(:team_member, team: team, user: colleague)
      auto_assign_to(colleague)

      post transfer_path, params: { team_id: team.id }, headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(conversation.reload).to have_attributes(team: team, assignee: colleague)
    end

    it 'keeps the AI paused when a conversation of an AI inbox goes to a team' do
      ai_conversation = conversation_in(ai_inbox, assignee: member)
      team = create(:team, account: account, allow_auto_assign: false)

      post "#{path}/#{ai_conversation.display_id}/transfer", params: { team_id: team.id }, headers: member.create_new_auth_token

      expect(CrmAiHandoff.paused_for?(ai_conversation)).to be(true)
      get path, headers: member.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('id')).to include(ai_conversation.display_id)
    end

    it 'refuses people who cannot answer the inbox, a missing target and long notes' do
      post transfer_path, params: { assignee_id: outsider.id }, headers: member.create_new_auth_token
      expect(response.parsed_body['error']).to eq('not_assignable')

      post transfer_path, params: {}, headers: member.create_new_auth_token
      expect(response.parsed_body['error']).to eq('target_missing')

      post transfer_path, params: { assignee_id: colleague.id, note: 'a' * 1001 }, headers: member.create_new_auth_token
      expect(response).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['error']).to eq('note_long')
      expect(conversation.reload.assignee).to eq(member)
    end

    it 'lets only the assignee or an administrator transfer' do
      post transfer_path, params: { assignee_id: member.id }, headers: colleague.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)

      post transfer_path, params: { assignee_id: colleague.id }, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:ok)
      expect(conversation.reload.assignee).to eq(colleague)
    end

    it 'does not use a team or person of another account' do
      other_account = create(:account)
      post transfer_path, params: { team_id: create(:team, account: other_account).id }, headers: member.create_new_auth_token
      expect(response).to have_http_status(:not_found)

      post transfer_path, params: { assignee_id: create(:user, account: other_account).id }, headers: member.create_new_auth_token
      expect(response).to have_http_status(:not_found)
      expect(conversation.reload.assignee).to eq(member)
    end
  end

  describe 'GET targets' do
    let(:conversation) { conversation_in(people_inbox, assignee: member) }

    it 'lists the people of the inbox and the teams' do
      team = create(:team, account: account, name: 'vendas')

      get "#{path}/#{conversation.display_id}/targets", headers: member.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['agents'].pluck('id')).to contain_exactly(admin.id, member.id, colleague.id)
      expect(response.parsed_body['teams']).to eq([{ 'id' => team.id, 'name' => 'vendas' }])
    end
  end
end
