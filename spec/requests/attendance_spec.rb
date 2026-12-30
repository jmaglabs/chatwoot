require 'rails_helper'

# "Só o atribuído responde": the responsible person does not leave a conversation, they transfer it or
# invite somebody to answer together; everyone involved is told in a window (ConversationAttendanceNotice).
RSpec.describe 'Who answers a conversation', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:other) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:team) { create(:team, account: account, allow_auto_assign: true) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: agent) }
  let(:base) { "/api/v1/accounts/#{account.id}" }
  let(:path) { "#{base}/conversations/#{conversation.display_id}" }

  before { [agent, colleague, other, admin].each { |user| create(:inbox_member, inbox: inbox, user: user) } }

  def call(user, verb, url, params = {})
    public_send(verb, url, params: params, headers: user.create_new_auth_token, as: :json)
    conversation.reload
    response
  end

  def attendance(user, action, params = {})
    call(user, :post, "#{path}/attendance/#{action}", params)
  end

  def answer(user, **params)
    call(user, :post, "#{path}/messages", { content: 'oi [TESTE]', **params })
  end

  def windows(user)
    call(user, :get, "#{base}/attendance_notices").parsed_body['payload']
  end

  def kinds(user)
    windows(user).pluck('kind')
  end

  def join(person)
    attendance(agent, :invite, user_ids: [person.id])
    call(person, :post, "#{base}/attendance_notices/#{windows(person).last['id']}/accept")
  end

  def history
    conversation.messages.activity.pluck(:content)
  end

  def line(key, **)
    I18n.t("conversations.activity.attendance.#{key}", **)
  end

  describe 'POST attendance/invite' do
    it 'asks a colleague in a window, with the note' do
      expect(attendance(agent, :invite, user_ids: [colleague.id], note: ' Cliente quer desconto ')).to have_http_status(:success)
      expect(response.parsed_body['meta']['invited_people'].pluck('id')).to eq([colleague.id])
      expect(response.parsed_body['meta']['co_assignees']).to be_empty

      invite = windows(colleague).sole
      expect(invite).to include('kind' => 'invite', 'note' => 'Cliente quer desconto')
      expect(invite['actor']['name']).to eq(agent.name)
      expect(invite['conversation']).to include('id' => conversation.display_id, 'contact_name' => conversation.contact.name,
                                                'inbox_name' => inbox.name, 'assignee_name' => agent.name, 'can_open' => true)
      expect(conversation.messages.where(private: true).sole).to have_attributes(content: 'Cliente quer desconto', sender: agent)
    end

    it 'lets the colleague answer the customer only after accepting' do
      attendance(agent, :invite, user_ids: [colleague.id])
      expect(answer(colleague)).to have_http_status(:forbidden)

      invite = windows(colleague).sole
      expect(call(colleague, :post, "#{base}/attendance_notices/#{invite['id']}/accept")).to have_http_status(:success)
      expect(response.parsed_body).to eq('conversation_id' => conversation.display_id)
      expect(conversation).to have_attributes(assignee: agent, co_assignees: [colleague], invited_people: [])
      expect(answer(colleague)).to have_http_status(:success)
    end

    it 'tells who invited that the colleague accepted' do
      join(colleague)

      expect(kinds(colleague)).to be_empty
      expect(kinds(agent)).to eq(['invite_accepted'])
      expect(history).to include(line(:invited, user_name: agent.name, names: colleague.name),
                                 line(:accepted, user_name: colleague.name, names: agent.name))
    end

    it 'tells who invited when the colleague refuses, and nothing changes' do
      attendance(agent, :invite, user_ids: [colleague.id])
      invite = windows(colleague).sole

      expect(call(colleague, :post, "#{base}/attendance_notices/#{invite['id']}/refuse")).to have_http_status(:no_content)
      expect(conversation).to have_attributes(co_assignees: [], invited_people: [])
      expect(kinds(agent)).to eq(['invite_refused'])
      expect(history).to include(line(:refused, user_name: colleague.name, names: agent.name))
      expect(answer(colleague)).to have_http_status(:forbidden)

      expect(call(colleague, :post, "#{base}/attendance_notices/#{invite['id']}/accept")).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['reason']).to eq('invite_over')
    end

    it 'sends the invitation to the bell too' do
      attendance(agent, :invite, user_ids: [colleague.id])

      expect(colleague.notifications.sole).to have_attributes(notification_type: 'conversation_invite', primary_actor: conversation,
                                                              secondary_actor: agent)
    end

    it 'is for the responsible person and administrators' do
      join(colleague)

      [colleague, other].each do |user|
        expect(attendance(user, :invite, user_ids: [other.id])).to have_http_status(:forbidden)
        expect(response.parsed_body['reason']).to eq('assignee_change_refused')
      end
      expect(attendance(admin, :invite, user_ids: [other.id])).to have_http_status(:success)
      expect(conversation.invited_people).to eq([other])
    end

    it 'explains why somebody cannot be invited' do
      {
        [outsider.id] => 'not_assignable', [agent.id] => 'nobody_to_invite', [] => 'nobody_to_invite'
      }.each do |ids, reason|
        expect(attendance(agent, :invite, user_ids: ids)).to have_http_status(:unprocessable_content)
        expect(response.parsed_body['reason']).to eq(reason)
      end
      attendance(agent, :invite, user_ids: [colleague.id], note: 'a' * 1001)
      expect(response.parsed_body['reason']).to eq('note_long')

      conversation.update!(status: :resolved)
      attendance(agent, :invite, user_ids: [colleague.id])
      expect(response.parsed_body['reason']).to eq('resolved')
      conversation.update!(status: :open, assignee: nil)
      attendance(admin, :invite, user_ids: [colleague.id])
      expect(response.parsed_body['reason']).to eq('needs_responsible')
      expect(ConversationAttendanceNotice.count).to eq(0)
    end

    it 'does not answer the invitation of someone else' do
      attendance(agent, :invite, user_ids: [colleague.id])
      invite = windows(colleague).sole

      expect(call(other, :post, "#{base}/attendance_notices/#{invite['id']}/accept")).to have_http_status(:not_found)
      expect(conversation.co_assignees).to be_empty
    end

    it 'ends with the attendance' do
      attendance(agent, :invite, user_ids: [colleague.id])
      conversation.update!(status: :resolved)

      expect(windows(colleague)).to be_empty
      expect(ConversationAttendanceNotice.sole).to have_attributes(outcome: 'cancelled')
    end
  end

  describe 'POST attendance/leave and remove' do
    before { join(colleague) }

    it 'lets the guest leave, and tells the responsible person' do
      expect(attendance(colleague, :leave)).to have_http_status(:success)

      expect(conversation).to have_attributes(assignee: agent, co_assignees: [])
      expect(kinds(agent)).to eq(%w[invite_accepted guest_left])
      expect(answer(colleague)).to have_http_status(:forbidden)
      expect(history).to include(line(:left, user_name: colleague.name))
    end

    it 'does not let the responsible person leave' do
      expect(attendance(agent, :leave)).to have_http_status(:unprocessable_content)
      expect(response.parsed_body['reason']).to eq('not_answering')
      expect(conversation.assignee).to eq(agent)
    end

    it 'takes a guest out, telling them' do
      expect(attendance(colleague, :remove, user_id: colleague.id)).to have_http_status(:forbidden)
      expect(attendance(agent, :remove, user_id: colleague.id)).to have_http_status(:success)
      expect(conversation.co_assignees).to be_empty
      expect(kinds(colleague)).to eq(['guest_removed'])
      expect(history).to include(line(:guest_removed, user_name: agent.name, names: colleague.name))
    end

    it 'takes an invitation back, without a window' do
      attendance(agent, :invite, user_ids: [other.id])
      expect(attendance(agent, :remove, user_id: other.id)).to have_http_status(:success)
      expect(conversation.invited_people).to be_empty
      expect(windows(other)).to be_empty
      expect(history).to include(line(:invite_cancelled, user_name: agent.name, names: other.name))
    end
  end

  describe 'POST attendance/transfer' do
    it 'passes it to a person, who is told, and the previous one answers no more' do
      expect(attendance(agent, :transfer, assignee_id: colleague.id, note: 'Combinado')).to have_http_status(:success)

      expect(response.parsed_body['meta']['assignee']['id']).to eq(colleague.id)
      expect(conversation).to have_attributes(assignee: colleague, co_assignees: [])
      expect(windows(colleague).sole).to include('kind' => 'transferred', 'note' => 'Combinado')
      expect(windows(agent)).to be_empty
      expect([answer(agent).status, answer(agent, private: true).status]).to eq([403, 200])
    end

    it 'leaves it in the queue of the team until somebody takes it, and the guests are told' do
      [agent, other].each { |user| create(:team_member, team: team, user: user) }
      join(colleague)

      expect(attendance(agent, :transfer, team_id: team.id)).to have_http_status(:success)
      expect(conversation).to have_attributes(team: team, assignee: nil, co_assignees: [])
      expect(kinds(colleague)).to eq(['moved'])
      expect(answer(agent)).to have_http_status(:forbidden)
    end

    it 'keeps the guests when it goes to a person' do
      join(colleague)
      attendance(agent, :transfer, assignee_id: other.id)

      expect(conversation).to have_attributes(assignee: other, co_assignees: [colleague])
    end

    it 'keeps the status, and is refused to who only answers it together' do
      join(colleague)
      conversation.update!(status: :snoozed, snoozed_until: 1.day.from_now)

      expect(attendance(colleague, :transfer, assignee_id: other.id)).to have_http_status(:forbidden)
      expect(attendance(agent, :transfer, assignee_id: other.id)).to have_http_status(:success)
      expect(conversation).to be_snoozed
    end

    it 'explains why it cannot be passed on' do
      { { assignee_id: agent.id } => 'already_with', { assignee_id: outsider.id } => 'not_assignable', {} => 'target_missing' }
        .each do |params, reason|
          expect(attendance(agent, :transfer, params)).to have_http_status(:unprocessable_content)
          expect(response.parsed_body['reason']).to eq(reason)
        end
      expect(conversation.assignee).to eq(agent)
    end
  end

  describe 'an administrator' do
    it 'takes it directly, and who had it goes on answering together' do
      perform_enqueued_jobs(only: Conversations::ActivityMessageJob) do
        expect(call(admin, :post, "#{path}/assignments", assignee_id: admin.id)).to have_http_status(:success)
      end

      expect(conversation).to have_attributes(assignee: admin, co_assignees: [agent])
      expect(answer(agent)).to have_http_status(:success)
      expect(kinds(agent)).to eq(['taken_over'])
      expect(history).to eq([I18n.t('conversations.activity.assignee.taken_over', user_name: admin.name, previous_name: agent.name)])
      expect(agent.notifications.last).to have_attributes(notification_type: 'conversation_taken_over', secondary_actor: admin)
    end

    it 'passes the conversation of a colleague on, who is told' do
      attendance(admin, :transfer, assignee_id: colleague.id)

      expect(kinds(agent)).to eq(['moved'])
      expect(kinds(colleague)).to eq(['transferred'])
    end
  end

  describe 'the team and the status' do
    it 'asks for a transfer when the team would take it from the responsible person' do
      expect(call(agent, :post, "#{path}/assignments", team_id: team.id)).to have_http_status(:forbidden)
      expect(response.parsed_body['reason']).to eq('transfer_needed')
      expect(call(other, :post, "#{path}/assignments", team_id: team.id)).to have_http_status(:forbidden)
      expect(response.parsed_body['reason']).to eq('assignee_change_refused')
      expect(conversation).to have_attributes(team: nil, assignee: agent)

      create(:team_member, team: team, user: agent)
      expect(call(agent, :post, "#{path}/assignments", team_id: team.id)).to have_http_status(:success)
      expect(conversation).to have_attributes(team: team, assignee: agent)
    end

    it 'keeps the status for who answers it' do
      join(colleague)

      expect(call(other, :post, "#{path}/toggle_status", status: 'resolved')).to have_http_status(:forbidden)
      expect(response.parsed_body['reason']).to eq('status_refused')
      expect(call(colleague, :post, "#{path}/toggle_status", status: 'resolved')).to have_http_status(:success)
      expect(call(colleague, :post, "#{path}/toggle_status", status: 'open')).to have_http_status(:success)
      expect(conversation).to have_attributes(status: 'open', assignee: agent, co_assignees: [colleague])
    end

    it 'gives a resolved one to the person who reopens it' do
      join(colleague)
      conversation.update!(status: :resolved)

      expect(call(other, :post, "#{path}/toggle_status", status: 'open')).to have_http_status(:success)
      expect(conversation).to have_attributes(status: 'open', assignee: other, co_assignees: [])
      expect(windows(agent).pluck('kind')).not_to include('taken_over', 'moved')
    end
  end

  describe 'blocking the contact' do
    it 'is for who answers it, as it also resolves' do
      expect(call(other, :post, "#{path}/mute")).to have_http_status(:forbidden)
      attendance(agent, :invite, user_ids: [colleague.id])
      expect(call(colleague, :post, "#{path}/mute")).to have_http_status(:forbidden)
      expect(response.parsed_body['reason']).to eq('status_refused')
      expect(conversation).to be_open
      expect(conversation.contact.reload).not_to be_blocked

      call(colleague, :post, "#{base}/attendance_notices/#{windows(colleague).sole['id']}/accept")
      expect(call(colleague, :post, "#{path}/mute")).to have_http_status(:success)
      expect(conversation).to be_resolved
    end

    it 'is refused also with the conversation resolved, and in a macro' do
      conversation.update!(status: :resolved)
      expect(call(other, :post, "#{path}/mute")).to have_http_status(:forbidden)

      macro = create(:macro, account: account, actions: [{ action_name: 'mute_conversation', action_params: [] }])
      Macros::ExecutionService.new(macro, conversation, other).perform
      expect(conversation.contact.reload).not_to be_blocked
    end
  end

  describe 'choosing who gets it' do
    it 'never leaves it with nobody because of an unknown person, nor gives it to who cannot open it' do
      [User.maximum(:id) + 100, outsider.id].each do |assignee_id|
        expect(call(agent, :post, "#{path}/assignments", assignee_id: assignee_id)).to have_http_status(:unprocessable_content)
        expect(response.parsed_body['reason']).to eq('not_assignable')
      end
      expect(conversation.assignee).to eq(agent)
    end

    it 'refuses the same in a bulk action, telling why' do
      params = { type: 'Conversation', ids: [conversation.display_id], fields: { assignee_id: outsider.id } }
      expect(Conversations::BulkOutcome.new(account: account, user: agent, params: params.with_indifferent_access).perform)
        .to eq(updated: 0, refused: { not_assignable: 1 })

      BulkActionsJob.perform_now(account: account, user: agent, params: params.with_indifferent_access)
      expect(conversation.reload.assignee).to eq(agent)
    end

    it 'asks again who answers it before passing it on' do
      call(admin, :post, "#{path}/assignments", assignee_id: admin.id)
      conversation.conversation_co_assignees.delete_all

      expect { Crm::AttendanceHandover.new(conversation: conversation, user: agent).transfer!(assignee: other) }
        .to raise_error(Crm::AttendanceHandover::Error, I18n.t('crm_attendance.errors.not_yours'))
      expect { Conversations::Invitations.new(conversation: conversation, user: agent).invite!([other]) }
        .to raise_error(Conversations::Invitations::Error, I18n.t('conversations.attendance.errors.not_yours'))
      expect(conversation.reload.assignee).to eq(admin)
    end
  end

  describe 'a resolved conversation of a colleague' do
    before { conversation.update!(status: :resolved) }

    it 'is only reopened by somebody else, never snoozed or set pending' do
      %w[snoozed pending].each do |status|
        expect(call(other, :post, "#{path}/toggle_status", status: status)).to have_http_status(:forbidden)
      end
      expect(conversation).to have_attributes(status: 'resolved', assignee: agent)
    end

    it 'goes to who reopens it in a bulk action' do
      BulkActionsJob.perform_now(account: account, user: other,
                                 params: { type: 'Conversation', ids: [conversation.display_id],
                                           fields: { status: 'open' } }.with_indifferent_access)
      expect(conversation.reload).to have_attributes(status: 'open', assignee: other)
    end

    it 'goes to who reopens it in a macro' do
      macro = create(:macro, account: account, actions: [{ action_name: 'change_status', action_params: ['open'] }])
      Macros::ExecutionService.new(macro, conversation, other).perform
      expect(conversation.reload).to have_attributes(status: 'open', assignee: other)
    end

    it 'stays with them when an administrator reopens it' do
      call(admin, :post, "#{path}/toggle_status", status: 'open')
      expect(conversation).to have_attributes(status: 'open', assignee: agent)
    end
  end

  describe 'waiting in the queue of a team' do
    before do
      [agent, other].each { |user| create(:team_member, team: team, user: user) }
      allow(OnlineStatusTracker).to receive(:get_available_users).and_return(other.id.to_s => 'online')
    end

    def snooze_and_reopen
      conversation.update!(status: :snoozed, snoozed_until: 1.day.from_now)
      conversation.update!(status: :open)
    end

    it 'is not handed out by the automatic assignment, until somebody takes it' do
      attendance(agent, :transfer, team_id: team.id)
      snooze_and_reopen

      expect(conversation.reload).to have_attributes(team: team, assignee: nil)
      expect(conversation).to be_waiting_for_team

      call(other, :post, "#{path}/assignments", assignee_id: other.id)
      expect(conversation).to have_attributes(assignee: other)
      expect(conversation).not_to be_waiting_for_team
    end

    it 'waits the same when a bulk action or a macro passes it to the team' do
      team.team_members.find_by(user: agent).destroy!
      BulkActionsJob.perform_now(account: account, user: agent,
                                 params: { type: 'Conversation', ids: [conversation.display_id],
                                           fields: { team_id: team.id } }.with_indifferent_access)
      expect(conversation.reload).to have_attributes(team: team, assignee: nil)
      expect(conversation).to be_waiting_for_team

      conversation.update!(assignee: agent, team: nil)
      macro = create(:macro, account: account, actions: [{ action_name: 'assign_team', action_params: [team.id] }])
      Macros::ExecutionService.new(macro, conversation.reload, agent).perform
      expect(conversation.reload).to have_attributes(team: team, assignee: nil)
      expect(conversation).to be_waiting_for_team
    end
  end

  describe 'giving it back to the AI' do
    let(:handoff) { create(:crm_ai_handoff, account: account, conversation: conversation, reason: 'reply_limit', summary: nil) }

    before do
      create(:crm_ai_agent, account: account).crm_ai_agent_inboxes.create!(inbox: inbox)
      conversation.update!(status: :open)
    end

    def give_back(user)
      call(user, :post, "#{base}/crm/ai_handoffs/#{handoff.id}/resolve")
    end

    it 'is for the responsible person and administrators only' do
      attendance(agent, :invite, user_ids: [colleague.id])
      call(colleague, :post, "#{base}/attendance_notices/#{windows(colleague).sole['id']}/accept")

      [other, colleague].each do |user|
        expect(give_back(user)).to have_http_status(:unprocessable_content)
        expect(response.parsed_body['message']).to eq(I18n.t('crm_ai_agents.errors.give_back_refused'))
      end
      expect(conversation).to have_attributes(assignee: agent, status: 'open')

      expect(give_back(agent)).to have_http_status(:success)
      expect(conversation.assignee).to be_nil
    end
  end

  describe 'the windows' do
    it 'close once read, but an invitation waits for its answer' do
      join(colleague)
      attendance(agent, :invite, user_ids: [other.id])
      mine = windows(agent).sole['id']
      invite = windows(other).sole['id']

      call(agent, :post, "#{base}/attendance_notices/close", ids: [mine, invite])
      call(other, :post, "#{base}/attendance_notices/close", ids: [invite])
      expect(windows(agent)).to be_empty
      expect(windows(other).pluck('id')).to eq([invite])
    end

    it 'keep only what the person does in the conversation now' do
      attendance(admin, :transfer, assignee_id: colleague.id)
      attendance(admin, :transfer, assignee_id: agent.id)

      expect(kinds(agent)).to eq(['transferred'])
      expect(kinds(colleague)).to eq(['moved'])
    end

    it 'are not opened by the system nor with the setting turned off' do
      conversation.update!(assignee: colleague)
      account.update!(reply_only_assignee: false)
      call(admin, :post, "#{path}/assignments", assignee_id: other.id)

      expect(conversation).to have_attributes(assignee: other, co_assignees: [])
      expect(ConversationAttendanceNotice.count).to eq(0)
    end

    it 'show the change at once on the screen of the person' do
      expect { attendance(agent, :invite, user_ids: [colleague.id]) }
        .to have_enqueued_job(ActionCableBroadcastJob).with([colleague.pubsub_token], 'attendance_notice.changed', anything)
    end
  end
end
