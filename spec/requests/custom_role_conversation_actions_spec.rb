require 'rails_helper'

# Answering, passing on and changing a conversation: refused by the server without the permission.
RSpec.describe 'Conversation actions of a custom role', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:team) { create(:team, account: account) }
  let(:permissions) { ['conversation_manage'] }
  let(:custom_role) { create(:custom_role, account: account, permissions: permissions) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: colleague) }
  let(:path) { "conversations/#{conversation.display_id}" }

  before do
    [agent, colleague].each { |user| create(:inbox_member, inbox: inbox, user: user) }
    agent.account_users.find_by(account: account).update!(custom_role: custom_role)
  end

  def api(verb, path, headers: agent.create_new_auth_token, **params)
    public_send(verb, "/api/v1/accounts/#{account.id}/#{path}", params: params, headers: headers, as: :json)
    response
  end

  def expect_refused(*requests)
    requests.each { |verb, path, params| expect(api(verb, path, **params.to_h)).to have_http_status(:unauthorized), "#{verb} #{path}" }
  end

  describe 'answering the customer' do
    let(:message) { create(:message, conversation: conversation, account: account, inbox: inbox, message_type: :outgoing, status: :failed) }

    it 'refuses everything that reaches the customer' do
      expect_refused([:post, "#{path}/messages", { content: 'oi' }], [:post, "#{path}/messages", { content: 'oi', private: 'false' }],
                     [:post, "#{path}/messages/#{message.id}/retry"], [:delete, "#{path}/messages/#{message.id}"],
                     [:post, "#{path}/payment_request", { amount_cents: 100 }], [:post, "#{path}/contact_info_request"],
                     [:post, "#{path}/shared_attachment/location", { latitude: -23.5, longitude: -46.6 }],
                     [:post, "#{path}/shared_attachment/contacts", { contact_ids: [conversation.contact_id] }],
                     [:post, "#{path}/messages/#{message.id}/reaction", { emoji: '👍' }],
                     [:delete, "#{path}/messages/#{message.id}/reaction"],
                     [:post, 'conversations', { inbox_id: inbox.id, contact_id: conversation.contact_id }])
      expect(conversation.messages.outgoing.pluck(:id)).to eq([message.id])
      expect(message.reload.content_attributes['deleted']).to be_nil
    end

    it 'keeps the private notes' do
      expect(api(:post, "#{path}/messages", content: 'nota', private: true)).to have_http_status(:success)
      note = conversation.messages.find_by!(private: true)
      expect(api(:delete, "#{path}/messages/#{note.id}")).to have_http_status(:success)
    end

    context 'with the permission' do
      let(:permissions) { %w[conversation_manage conversation_reply contact_view] }

      it 'answers once the conversation is theirs' do
        # Only the assignee answers the customer (Conversations::ReplyRule).
        expect(api(:post, "#{path}/messages", content: 'oi')).to have_http_status(:forbidden)

        conversation.update!(assignee: agent)
        expect(api(:post, "#{path}/messages", content: 'oi')).to have_http_status(:success)
      end

      it 'does not start a conversation already passed to someone else' do
        contact_inbox = create(:contact_inbox, inbox: inbox, contact: create(:contact, account: account))
        start = { inbox_id: inbox.id, contact_id: contact_inbox.contact_id, source_id: contact_inbox.source_id }

        expect_refused([:post, 'conversations', start.merge(assignee_id: colleague.id)], [:post, 'conversations', start.merge(team_id: team.id)])
        expect(api(:post, 'conversations', **start, assignee_id: agent.id)).to have_http_status(:success)
      end
    end
  end

  describe 'passing the conversation on' do
    let(:permissions) { %w[conversation_manage conversation_update conversation_reply attendance_view] }

    it 'refuses another person, a team or taking it from who has it' do
      expect_refused([:post, "#{path}/assignments", { assignee_id: agent.id }], [:post, "#{path}/assignments", { assignee_id: nil }],
                     [:post, "#{path}/assignments", { team_id: team.id }], [:post, "#{path}/participants", { user_ids: [colleague.id] }],
                     [:post, 'bulk_actions', { type: 'Conversation', ids: [conversation.display_id], fields: { assignee_id: agent.id } }],
                     [:post, 'bulk_actions', { type: 'Conversation', ids: [conversation.display_id], fields: { team_id: team.id } }])
      expect(conversation.reload).to have_attributes(assignee: colleague, team: nil)
    end

    it 'does not transfer its own conversation from Atendimento' do
      conversation.update!(assignee: agent)

      expect_refused([:post, "crm/attendance/#{conversation.display_id}/transfer", { assignee_id: colleague.id }])
    end

    it 'lets the person take what nobody has and follow what they see' do
      conversation.update!(assignee: nil)

      expect(api(:post, "#{path}/assignments", assignee_id: agent.id)).to have_http_status(:success)
      expect(conversation.reload.assignee).to eq(agent)
      expect(api(:post, "#{path}/participants", user_ids: [agent.id])).to have_http_status(:success)
      expect(api(:delete, "#{path}/participants", user_ids: [agent.id])).to have_http_status(:success)
    end

    it 'does not remove who already follows it' do
      conversation.conversation_participants.find_or_create_by!(user: colleague)

      expect_refused([:patch, "#{path}/participants", { user_ids: [agent.id] }], [:delete, "#{path}/participants", { user_ids: [colleague.id] }])
      expect(conversation.conversation_participants.pluck(:user_id)).to include(colleague.id)
    end
  end

  describe 'changing the conversation' do
    let(:permissions) { %w[conversation_manage conversation_assign conversation_reply] }

    it 'refuses status, priority, labels, mute, attributes and the bulk actions' do
      bulk = { type: 'Conversation', ids: [conversation.display_id] }
      expect_refused([:post, "#{path}/toggle_status", { status: 'resolved' }], [:post, "#{path}/toggle_priority", { priority: 'urgent' }],
                     [:patch, path, { priority: 'urgent' }], [:post, "#{path}/labels", { labels: ['vip'] }], [:post, "#{path}/mute"],
                     [:post, "#{path}/unmute"], [:post, "#{path}/custom_attributes", { custom_attributes: { a: 1 } }],
                     [:post, 'bulk_actions', bulk.merge(fields: { status: 'resolved' })],
                     [:post, 'bulk_actions', bulk.merge(fields: { assignee_id: agent.id, status: 'resolved' })],
                     [:post, 'bulk_actions', bulk.merge(labels: { add: ['vip'] })])
      expect(conversation.reload).to have_attributes(status: 'open', priority: nil, label_list: [])
    end

    it 'still passes conversations on in bulk' do
      expect(api(:post, 'bulk_actions', type: 'Conversation', ids: [conversation.display_id], fields: { assignee_id: agent.id }))
        .to have_http_status(:success)
    end
  end

  describe 'sending the conversation by e-mail' do
    it 'needs the permission to download it' do
      expect_refused([:post, "#{path}/transcript", { email: 'ana@example.com' }])
    end
  end

  describe 'macros' do
    let(:permissions) { %w[conversation_manage conversation_update] }

    def macro_with(*names)
      actions = names.map { |name| { action_name: name, action_params: ['oi'] } }
      create(:macro, account: account, created_by: agent, updated_by: agent, visibility: :global, actions: actions)
    end

    it 'refuses the ones that do what the role does not' do
      %w[send_message assign_team send_email_transcript].each do |action|
        expect_refused([:post, "macros/#{macro_with('add_label', action).id}/execute", { conversation_ids: [conversation.display_id] }])
      end
      expect(api(:post, "macros/#{macro_with('add_label', 'add_private_note').id}/execute", conversation_ids: [conversation.display_id]))
        .to have_http_status(:success)
    end

    it 'does not run one queued before the role changed' do
      MacrosExecutionJob.perform_now(macro_with('send_message'), conversation_ids: [conversation.display_id], user: agent)

      expect(conversation.messages.outgoing).to be_empty
    end
  end

  describe 'agent bots' do
    let(:agent_bot) { create(:agent_bot, account: account) }

    it 'keeps them working: they have no role' do
      create(:agent_bot_inbox, inbox: inbox, agent_bot: agent_bot)
      headers = { api_access_token: agent_bot.access_token.token }

      expect(api(:post, "#{path}/messages", headers: headers, content: 'oi')).to have_http_status(:success)
      expect(api(:post, "#{path}/labels", headers: headers, labels: ['vip'])).to have_http_status(:success)
      expect(api(:post, "#{path}/assignments", headers: headers, assignee_id: agent.id)).to have_http_status(:success)
      expect(api(:post, "#{path}/toggle_status", headers: headers, status: 'resolved')).to have_http_status(:success)
    end
  end
end
