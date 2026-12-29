require 'rails_helper'

# "Conversa nova nasce pendente": a person takes the conversation to answer it,
# which opens it, and an open conversation never goes back to pending.
RSpec.describe 'New conversations are born pending', type: :request do
  let(:account) { create(:account, new_conversations_pending: true) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }
  let(:contact) { create(:contact, account: account) }
  let(:contact_inbox) { create(:contact_inbox, inbox: inbox, contact: contact) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: nil) }
  let(:path) { "conversations/#{conversation.display_id}" }
  let(:no_return) { I18n.t('conversations.pending_rule.no_return') }

  before { [agent, colleague, admin].each { |user| create(:inbox_member, inbox: inbox, user: user) } }

  def api(verb, path, user: agent, headers: user.create_new_auth_token, **params)
    public_send(verb, "/api/v1/accounts/#{account.id}/#{path}", params: params, headers: headers, as: :json)
    conversation.reload if conversation.persisted?
    response
  end

  def take(user = agent)
    api(:post, "#{path}/assignments", user: user, assignee_id: user.id)
  end

  describe 'answering' do
    it 'needs the person to take the conversation, which opens it' do
      expect(api(:post, "#{path}/messages", content: 'oi [TESTE]')).to have_http_status(:forbidden)
      expect(response.parsed_body).to include('reason' => 'pending', 'error' => I18n.t('conversations.reply_rule.pending'))

      expect(take).to have_http_status(:success)
      expect(conversation).to have_attributes(status: 'open', assignee: agent)
      expect(api(:post, "#{path}/messages", content: 'oi [TESTE]')).to have_http_status(:success)
    end

    it 'does not take the assignment made by the system as taking it' do
      conversation.update!(assignee: agent)
      expect(conversation).to be_pending
      expect(api(:post, "#{path}/messages", content: 'oi [TESTE]')).to have_http_status(:forbidden)

      expect(take).to have_http_status(:success)
      expect(conversation).to have_attributes(status: 'open', assignee: agent)
    end

    it 'lets another person take what the system gave to someone' do
      conversation.update!(assignee: colleague)

      expect(take).to have_http_status(:success)
      expect(conversation).to have_attributes(status: 'open', assignee: agent)
    end

    it 'holds also with "Só o atribuído responde" off, and keeps private notes free' do
      account.update!(reply_only_assignee: false)

      expect(api(:post, "#{path}/messages", content: 'oi [TESTE]')).to have_http_status(:forbidden)
      expect(api(:post, "#{path}/messages", content: 'nota', private: true)).to have_http_status(:success)
      expect(conversation).to be_pending
    end

    it 'keeps it pending when an integration answers with an administrator token' do
      headers = { api_access_token: admin.access_token.token }

      expect(api(:post, "#{path}/messages", headers: headers, content: 'aviso')).to have_http_status(:success)
      expect(conversation).to be_pending
    end
  end

  # Not replies, but they reach the customer too. "Só o atribuído responde" does not hold them.
  describe 'what else reaches the customer' do
    let(:refusal) { { 'reason' => 'pending', 'error' => I18n.t('conversations.reply_rule.pending') } }

    def expect_refused
      expect(response).to have_http_status(:forbidden)
      expect(response.parsed_body).to eq(refusal)
      expect(conversation).to be_pending
    end

    it 'holds the video call and its link until a person takes the conversation' do
      expect { api(:post, "#{path}/video_call") }.not_to change(ConversationVideoCall, :count)
      expect_refused

      ConversationVideoCall.create!(account: account, conversation: conversation, created_by: agent, expires_at: 1.hour.from_now)
      expect { api(:post, "#{path}/video_call/send_link") }.not_to change(Message, :count)
      expect_refused

      take
      expect { api(:post, "#{path}/video_call/send_link") }.to change { conversation.messages.outgoing.count }.by(1)
      expect(response).to have_http_status(:success)
    end

    it 'holds a reaction' do
      message = create(:message, account: account, inbox: inbox, conversation: conversation)

      api(:post, "#{path}/messages/#{message.id}/reaction", emoji: '👍')
      expect_refused
    end

    it 'holds a follow-up started by hand until a person takes the conversation' do
      flow = create(:crm_followup_flow, :active, account: account)
      expect { api(:post, "#{path}/crm_followup_runs", flow_id: flow.id) }.not_to change(CrmFollowupRun, :count)
      expect_refused

      take
      expect(api(:post, "#{path}/crm_followup_runs", flow_id: flow.id)).to have_http_status(:created)
    end

    it 'changes nothing with the rule off, whoever has the conversation' do
      account.update!(new_conversations_pending: nil)
      conversation.update!(status: :pending, assignee: colleague)

      expect(api(:post, "#{path}/video_call")).to have_http_status(:success)
    end
  end

  describe 'opening and going back' do
    it 'gives to the person the conversation they open' do
      expect(api(:post, "#{path}/toggle_status", user: admin, status: 'open')).to have_http_status(:success)
      expect(conversation).to have_attributes(status: 'open', assignee: admin)
    end

    it 'gives it to who opens it also when the system had chosen someone' do
      conversation.update!(assignee: colleague)

      expect(api(:post, "#{path}/toggle_status", status: 'open')).to have_http_status(:success)
      expect(conversation).to have_attributes(status: 'open', assignee: agent)
    end

    it 'never goes back to pending' do
      take

      expect(api(:post, "#{path}/toggle_status", status: 'pending')).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(no_return)
      expect(api(:post, "#{path}/toggle_status", user: admin, status: 'pending')).to have_http_status(:unprocessable_content)
      expect(conversation).to be_open
    end

    it 'does not go back from resolved either, and reopens with who reopens it' do
      expect(api(:post, "#{path}/toggle_status", status: 'resolved')).to have_http_status(:success)
      expect(api(:post, "#{path}/toggle_status", status: 'pending')).to have_http_status(:unprocessable_content)
      expect(conversation).to be_resolved

      expect(api(:post, "#{path}/toggle_status", status: 'open')).to have_http_status(:success)
      expect(conversation).to have_attributes(status: 'open', assignee: agent)
    end

    it 'is taken before it is snoozed' do
      expect(api(:post, "#{path}/toggle_status", status: 'snoozed')).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('conversations.pending_rule.take_before_snooze'))
    end

    it 'changes nothing in an account without the rule' do
      account.update!(new_conversations_pending: nil)
      expect(conversation).to be_open

      expect(api(:post, "#{path}/toggle_status", status: 'pending')).to have_http_status(:success)
      expect(conversation).to be_pending
      take
      expect(conversation).to be_pending
    end
  end

  describe 'a conversation started by the team' do
    let(:start) { { inbox_id: inbox.id, contact_id: contact.id, source_id: contact_inbox.source_id, message: { content: 'oi [TESTE]' } } }

    before { conversation }

    it 'is born open, with who started it' do
      expect(api(:post, 'conversations', **start)).to have_http_status(:success)
      expect(account.conversations.last).to have_attributes(status: 'open', assignee: agent)
      expect(account.conversations.last.messages.outgoing.count).to eq(1)
    end

    it 'takes the old conversation of an inbox with a single one' do
      inbox.update!(lock_to_single_conversation: true)
      old = create(:conversation, account: account, inbox: inbox, contact: contact, contact_inbox: contact_inbox, assignee: nil)

      expect(api(:post, 'conversations', **start)).to have_http_status(:success)
      expect(old.reload).to have_attributes(status: 'open', assignee: agent)
    end

    it 'is pending when an integration creates it without an assignee' do
      api(:post, 'conversations', headers: { api_access_token: admin.access_token.token }, **start.except(:message))
      expect(account.conversations.last).to have_attributes(status: 'pending', assignee: nil)
    end
  end

  describe 'the lists' do
    let!(:taken) { create(:conversation, account: account, inbox: inbox, assignee: agent).tap { |item| item.update_columns(status: 0) } } # rubocop:disable Rails/SkipsModelValidations
    let!(:resolved) { create(:conversation, account: account, inbox: inbox, assignee: nil, status: :resolved) }

    before { conversation }

    it 'shows open and pending together' do
      api(:get, 'conversations?status=active&assignee_type=all')
      ids = response.parsed_body.dig('data', 'payload').pluck('id')
      expect(ids).to contain_exactly(conversation.display_id, taken.display_id)
      expect(ids).not_to include(resolved.display_id)
    end

    it 'keeps in the queue of Atendimento what waits for a person, also when the system chose someone' do
      conversation.update!(assignee: colleague)

      expect(attendance.conversations('queue')).to contain_exactly(conversation)
      expect(attendance.conversations('mine')).to contain_exactly(taken)
      api(:post, "crm/attendance/#{conversation.display_id}/take")
      expect(conversation).to have_attributes(status: 'open', assignee: agent)
      expect(attendance.conversations('queue')).to be_empty
    end

    it 'shows with the bot only what the bot still answers' do
      create(:agent_bot_inbox, inbox: inbox, agent_bot: create(:agent_bot, account: account))
      expect(attendance.conversations('automatic')).to contain_exactly(conversation)
      expect(attendance.conversations('queue')).to be_empty

      conversation.bot_handoff!
      expect(attendance.conversations('automatic')).to be_empty
      expect(attendance.conversations('guidance').or(attendance.conversations('queue'))).to contain_exactly(conversation)
    end

    def attendance
      Crm::Attendance.new(account: account, user: agent, administrator: true)
    end
  end

  describe 'giving back to the AI' do
    include ActiveJob::TestHelper

    let(:handoff) { create(:crm_ai_handoff, account: account, conversation: conversation, reason: 'requested_by_ai') }
    let(:guidance) { { guidance: 'Pode oferecer o plano anual.' } }

    before do
      create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)
      handoff
    end

    it 'is refused once a person opened it' do
      api(:post, "crm/ai_handoffs/#{handoff.id}/acknowledge")
      expect(conversation).to have_attributes(status: 'open', assignee: agent)
      expect(response.parsed_body.dig('payload', 'can_give_back')).to be(false)

      give_back = api(:post, "crm/ai_handoffs/#{handoff.id}/resolve", guidance: 'Pode oferecer o plano anual.')
      expect(give_back).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.conversation_taken'))
      expect(conversation).to have_attributes(status: 'open', assignee: agent)
      expect(handoff.reload.status).to eq('acknowledged')
    end

    it 'is fine while nobody took it' do
      api(:get, "crm/ai_handoffs?conversation_id=#{conversation.display_id}")
      expect(response.parsed_body.dig('payload', 0, 'can_give_back')).to be(true)

      expect(api(:post, "crm/ai_handoffs/#{handoff.id}/resolve", guidance: 'Pode oferecer o plano anual.')).to have_http_status(:success)
      expect(conversation).to be_pending
      expect(handoff.reload.status).to eq('released')
    end

    # Opened by the AI or the system before the rule was on, as it did then.
    def open_with_nobody
      conversation.update_columns(status: 0, assignee_id: nil) # rubocop:disable Rails/SkipsModelValidations
    end

    def can_give_back
      api(:get, "crm/ai_handoffs?conversation_id=#{conversation.display_id}")
      notice = response.parsed_body.dig('payload', 0, 'can_give_back')
      api(:get, "crm/attendance?conversation_id=#{conversation.display_id}")
      card = response.parsed_body['payload'].find { |item| item['conversation_id'] == conversation.display_id }
      expect(card.dig('handoff', 'can_give_back')).to be(notice) if card
      notice
    end

    def give_back(**params)
      api(:post, "crm/ai_handoffs/#{handoff.id}/resolve", **params)
    end

    def expect_taken(**params)
      expect(can_give_back).to be(false)
      expect { give_back(**params) }.not_to(change { [conversation.reload.status, conversation.assignee_id, handoff.reload.status] })
      expect(response.parsed_body).to eq('message' => I18n.t('crm_ai_agents.errors.conversation_taken'))
    end

    %i[pending open].each do |status|
      it "lets the AI answer following the guidance when it is #{status} and nobody took it" do
        client = instance_double(Crm::Ai::Client, reason_with: nil)
        allow(Crm::Ai::Client).to receive(:new).and_return(client)
        allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Temos o plano anual.', tool_calls: [], usage: nil))
        create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: 'Tem plano anual?')
        open_with_nobody if status == :open
        expect(can_give_back).to be(true)

        perform_enqueued_jobs(only: [Crm::AiAgents::GuidanceJob, Crm::OutboundDeliveryJob]) do
          expect(api(:post, "crm/ai_handoffs/#{handoff.id}/resolve", **guidance)).to have_http_status(:success)
        end

        expect(conversation).to have_attributes(status: 'pending', assignee_id: nil)
        expect(handoff.reload.status).to eq('released')
        expect(conversation.messages.outgoing.where(private: false).pluck(:content)).to eq(['Temos o plano anual.'])
      end
    end

    it 'goes back directly from open when the AI has no doubt, and asks for guidance when it has' do
      open_with_nobody
      api(:post, "crm/ai_handoffs/#{handoff.id}/resolve")
      expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.guidance_needed'))
      expect(conversation).to be_open

      handoff.update!(reason: 'reply_limit', summary: nil)
      expect(api(:post, "crm/ai_handoffs/#{handoff.id}/resolve")).to have_http_status(:success)
      expect(conversation).to be_pending
    end

    it 'is refused when a person was assigned, also in one the AI opened' do
      open_with_nobody
      conversation.update!(assignee: agent)

      expect_taken(**guidance)
      expect_taken
    end

    it 'is refused when a person answered it, here or from the phone, with nobody assigned' do
      open_with_nobody
      answer = create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :outgoing, sender: agent)
      handoff.update!(status: 'open', acknowledged_by: nil)
      expect_taken(**guidance)

      answer.update!(sender: nil, content_attributes: { external_echo: true })
      expect_taken(**guidance)
    end

    it 'is refused when a person took it and left it, whatever the way they took it' do
      take
      expect(handoff.reload).to have_attributes(status: 'acknowledged', acknowledged_by: agent)
      api(:post, "#{path}/assignments", assignee_id: nil)
      expect(conversation).to have_attributes(status: 'open', assignee_id: nil)
      expect_taken(**guidance)
    end

    describe 'one already open, once a person had it and left it' do
      before { open_with_nobody }

      def expect_kept_with_team
        expect(handoff.reload).to have_attributes(status: 'acknowledged', acknowledged_by: agent)
        api(:post, "#{path}/assignments", user: conversation.assignee, assignee_id: nil)
        expect(conversation).to have_attributes(status: 'open', assignee_id: nil)
        expect_taken(**guidance)
      end

      it 'is refused when the person took it' do
        take
        expect(conversation.assignee).to eq(agent)
        expect_kept_with_team
      end

      it 'is refused when the person gave it to a colleague' do
        api(:post, "#{path}/assignments", assignee_id: colleague.id)
        expect(conversation.assignee).to eq(colleague)
        expect_kept_with_team
      end

      it 'is refused when it was assigned with others at once' do
        perform_enqueued_jobs(only: BulkActionsJob) do
          api(:post, 'bulk_actions', type: 'Conversation', ids: [conversation.display_id], fields: { assignee_id: agent.id })
        end
        expect(conversation.assignee).to eq(agent)
        expect_kept_with_team
      end
    end

    it 'may go back when only the system had assigned it' do
      open_with_nobody
      conversation.update!(assignee: agent)
      conversation.update!(assignee: nil)

      expect(handoff.reload.status).to eq('open')
      expect(can_give_back).to be(true)
    end

    it 'is refused when a person opened it and left it' do
      api(:post, "#{path}/toggle_status", user: admin, status: 'open')
      expect(handoff.reload).to have_attributes(status: 'acknowledged', acknowledged_by: admin)
      api(:post, "#{path}/assignments", user: admin, assignee_id: nil)
      expect_taken(**guidance)
    end

    it 'keeps the AI quiet after a person took one without an alert and left it' do
      handoff.release!
      take
      api(:post, "#{path}/assignments", assignee_id: nil)

      expect(CrmAiHandoff.paused.find_by(conversation: conversation)).to have_attributes(status: 'acknowledged')
      expect(can_give_back).to be(false)
    end

    it 'opens no other way back to pending' do
      open_with_nobody

      expect(api(:post, "#{path}/toggle_status", status: 'pending')).to have_http_status(:unprocessable_content)
      expect { conversation.pending! }.to raise_error(ActiveRecord::RecordInvalid)
      expect(conversation.reload).to be_open
    end
  end

  it 'is a setting of the account' do
    put "/api/v1/accounts/#{account.id}", params: { new_conversations_pending: false }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:success)
    expect(account.reload.new_conversations_pending).to be(false)
  end
end
