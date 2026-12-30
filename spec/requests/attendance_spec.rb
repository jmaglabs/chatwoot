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
