require 'rails_helper'

# "Também atendem": more than one person answers a conversation. The assignee
# stays the one in assignee_id. Added directly with "Só o atribuído responde"
# off; with it on they are invited (spec/requests/attendance_spec.rb).
RSpec.describe 'People who also answer a conversation', type: :request do
  let(:account) { create(:account) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:colleague) { create(:user, account: account, role: :agent) }
  let(:other) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox, assignee: agent) }
  let(:base) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}" }

  before { [agent, colleague, other, admin].each { |user| create(:inbox_member, inbox: inbox, user: user) } }

  def set_co_assignees(user, ids)
    patch "#{base}/co_assignees", params: { user_ids: ids }, headers: user.create_new_auth_token, as: :json
    response
  end

  def answer(user)
    post "#{base}/messages", params: { content: 'oi [TESTE]' }, headers: user.create_new_auth_token, as: :json
    response
  end

  def join(*people)
    people.each { |person| conversation.conversation_co_assignees.create!(user: person, created_by: agent) }
  end

  describe 'PATCH co_assignees' do
    it 'invites the colleague, once' do
      expect(set_co_assignees(agent, [agent.id, colleague.id])).to have_http_status(:success)
      expect(response.parsed_body).to be_empty
      expect(conversation.reload).to have_attributes(co_assignees: [], invited_people: [colleague])
      expect(set_co_assignees(agent, [colleague.id])).to have_http_status(:success) # already invited
      expect(conversation.open_invites.count).to eq(1)
    end

    it 'lets the colleague answer the customer too once they accept' do
      set_co_assignees(agent, [colleague.id])
      expect(answer(colleague)).to have_http_status(:forbidden)

      invite = ConversationAttendanceNotice.open_invites.sole
      Conversations::Invitations.new(conversation: invite.conversation, user: colleague).accept!(invite)
      expect(answer(colleague)).to have_http_status(:success)
      expect(answer(agent)).to have_http_status(:success)
      expect(answer(other)).to have_http_status(:forbidden)
    end

    it 'writes who added and removed whom, and tells the people added, with the rule off' do
      account.update!(reply_only_assignee: false)

      expect { set_co_assignees(agent, [colleague.id]) }
        .to change { Notification.where(user: colleague, notification_type: 'conversation_assignment').count }.by(1)
      set_co_assignees(agent, [])

      notes = conversation.messages.activity.pluck(:content)
      expect(notes).to include(I18n.t('conversations.activity.co_assignees.added', user_name: agent.name, names: colleague.name))
      expect(notes).to include(I18n.t('conversations.activity.co_assignees.removed', user_name: agent.name, names: colleague.name))
      expect(conversation.reload.co_assignees).to be_empty
    end

    it 'lets the assignee and an administrator change the list, nobody else' do
      join(colleague)

      expect(set_co_assignees(other, [colleague.id, other.id])).to have_http_status(:forbidden)
      expect(response.parsed_body['error']).to include(agent.name)
      expect(set_co_assignees(colleague, [colleague.id, other.id])).to have_http_status(:forbidden)
      expect(set_co_assignees(admin, [other.id])).to have_http_status(:success)
      expect(conversation.reload).to have_attributes(co_assignees: [], invited_people: [other])
    end

    it 'lets whoever can assign change it when "Só o atribuído responde" is off' do
      account.update!(reply_only_assignee: false)

      expect(set_co_assignees(other, [other.id])).to have_http_status(:success)
    end

    it 'needs a person assigned and people of the inbox' do
      conversation.update!(assignee: nil)
      expect(set_co_assignees(admin, [colleague.id])).to have_http_status(:unprocessable_entity)

      conversation.update!(assignee: agent)
      expect(set_co_assignees(agent, [outsider.id])).to have_http_status(:unprocessable_entity)
      expect(conversation.reload.co_assignees).to be_empty
    end

    it 'never lists the assignee among the others' do
      account.update!(reply_only_assignee: false)
      set_co_assignees(agent, [agent.id, colleague.id])

      expect(conversation.reload.co_assignees).to eq([colleague])
    end
  end

  describe 'when the assignee changes' do
    before { join(colleague, other) }

    it 'takes the new assignee out of the others and keeps the rest' do
      post "#{base}/assignments", params: { assignee_id: colleague.id }, headers: agent.create_new_auth_token, as: :json

      expect(conversation.reload.assignee).to eq(colleague)
      expect(conversation.co_assignees).to eq([other])
    end

    it 'does not let a person who also answers pass the conversation on' do
      post "#{base}/assignments", params: { assignee_id: admin.id }, headers: other.create_new_auth_token, as: :json

      expect(response).to have_http_status(:forbidden)
      expect(conversation.reload.assignee).to eq(agent)
    end

    it 'leaves nobody answering when nobody is assigned' do
      conversation.update!(assignee: nil)

      expect(conversation.reload.co_assignees).to be_empty
    end
  end

  describe 'the conversation lists' do
    before { join(colleague) }

    it 'shows the others next to the assignee' do
      get base, headers: colleague.create_new_auth_token, as: :json

      expect(response.parsed_body['meta']['assignee']['id']).to eq(agent.id)
      expect(response.parsed_body['meta']['co_assignees'].pluck('id')).to eq([colleague.id])
    end

    it 'puts the conversation in "Minhas" of the people who also answer it' do
      get "/api/v1/accounts/#{account.id}/conversations", params: { assignee_type: 'me' },
                                                          headers: colleague.create_new_auth_token, as: :json

      expect(response.parsed_body['data']['payload'].pluck('id')).to eq([conversation.display_id])
      expect(response.parsed_body['data']['meta']['mine_count']).to eq(1)
    end
  end
end
