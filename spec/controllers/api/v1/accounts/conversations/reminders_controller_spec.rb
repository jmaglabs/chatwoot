require 'rails_helper'

RSpec.describe 'Conversation reminders API', type: :request do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:creator) { create(:user, account: account, role: :agent) }
  let(:target) { create(:user, account: account, role: :agent) }
  let(:teammate) { create(:user, account: account, role: :agent) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/conversations/#{conversation.display_id}/reminders" }

  before do
    create(:inbox_member, inbox: conversation.inbox, user: creator)
    create(:inbox_member, inbox: conversation.inbox, user: target)
    create(:inbox_member, inbox: conversation.inbox, user: teammate)
  end

  def reminder_params(overrides = {})
    {
      conversation_reminder: {
        user_id: target.id,
        remind_at: 2.hours.from_now.iso8601,
        note: 'Ligar para confirmar o orçamento',
        cancel_on_reply: false
      }.merge(overrides)
    }
  end

  describe 'GET /reminders' do
    it 'lists pending reminders first by remind_at then finished by updated_at descending' do
      later = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                             remind_at: 4.hours.from_now)
      sooner = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                              remind_at: 2.hours.from_now)
      old_done = travel_to(2.hours.ago) do
        create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                       status: :done, completed_at: 1.hour.ago)
      end
      new_done = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                                status: :cancelled, cancelled_reason: 'customer_replied')

      get path, headers: creator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      payload = response.parsed_body.fetch('payload')
      expect(payload.pluck('id')).to eq([sooner.id, later.id, new_done.id, old_done.id])
      expect(payload.first).to include(
        'conversation_id' => conversation.display_id,
        'account_id' => account.id,
        'note' => sooner.note,
        'status' => 'scheduled',
        'cancel_on_reply' => false,
        'can_manage' => true
      )
      expect(payload.first.fetch('user')).to include('id' => target.id, 'name' => target.name)
      expect(payload.first.fetch('created_by')).to include('id' => creator.id, 'name' => creator.name)
      expect(payload.first.fetch('conversation')).to include(
        'display_id' => conversation.display_id,
        'contact_name' => conversation.contact.name,
        'inbox_id' => conversation.inbox_id,
        'inbox_name' => conversation.inbox.name
      )
    end

    it 'rejects an agent without access to the conversation' do
      get path, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'rejects an agent bot' do
      bot = create(:agent_bot, account: account)
      create(:agent_bot_inbox, inbox: conversation.inbox, agent_bot: bot)

      get path, headers: { api_access_token: bot.access_token.token }, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST /reminders' do
    it 'creates a reminder for a colleague who can see the conversation' do
      post path, params: reminder_params, headers: creator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body).to include(
        'conversation_id' => conversation.display_id,
        'account_id' => account.id,
        'status' => 'scheduled',
        'note' => 'Ligar para confirmar o orçamento',
        'cancel_on_reply' => false,
        'can_manage' => true
      )
      expect(body.fetch('user').fetch('id')).to eq(target.id)
      expect(body.fetch('created_by').fetch('id')).to eq(creator.id)
      reminder = ConversationReminder.find(body.fetch('id'))
      expect(reminder.created_by).to eq(creator)
      expect(reminder.armed_at).to be_present
    end

    it 'returns validation errors in the response' do
      post path, params: reminder_params(remind_at: 10.seconds.from_now.iso8601),
                 headers: creator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.fetch('message')).to include('at least 1 minute')
    end

    it 'rejects a target user without access to the conversation' do
      post path, params: reminder_params(user_id: outsider.id), headers: creator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.fetch('message')).to include('does not have access')
    end

    it 'rejects an agent bot' do
      bot = create(:agent_bot, account: account)
      create(:agent_bot_inbox, inbox: conversation.inbox, agent_bot: bot)

      post path, params: reminder_params, headers: { api_access_token: bot.access_token.token }, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'PATCH /reminders/:id' do
    let(:reminder) do
      create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator, note: 'Original')
    end

    it 'allows the creator to edit note, target and cancel_on_reply' do
      patch "#{path}/#{reminder.id}",
            params: { conversation_reminder: { note: 'Atualizado', user_id: teammate.id, cancel_on_reply: true } },
            headers: creator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('note' => 'Atualizado', 'cancel_on_reply' => true, 'can_manage' => true)
      expect(response.parsed_body.dig('user', 'id')).to eq(teammate.id)
      expect(reminder.reload.user).to eq(teammate)
    end

    it 'allows the target to edit' do
      patch "#{path}/#{reminder.id}", params: { conversation_reminder: { note: 'Pelo alvo' } },
                                      headers: target.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(reminder.reload.note).to eq('Pelo alvo')
    end

    it 'allows an administrator to edit' do
      patch "#{path}/#{reminder.id}", params: { conversation_reminder: { note: 'Pelo admin' } },
                                      headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(reminder.reload.note).to eq('Pelo admin')
    end

    it 'does not allow another agent with inbox access to edit' do
      patch "#{path}/#{reminder.id}", params: { conversation_reminder: { note: 'Não pode' } },
                                      headers: teammate.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(reminder.reload.note).to eq('Original')
    end

    it 'does not allow an agent without inbox access to edit' do
      patch "#{path}/#{reminder.id}", params: { conversation_reminder: { note: 'Não pode' } },
                                      headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(reminder.reload.note).to eq('Original')
    end

    it 'reschedules a notified reminder, resetting status and notification fields' do
      reminder = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator,
                                                status: :notified, notified_at: 10.minutes.ago, armed_at: 1.hour.ago)

      freeze_time do
        patch "#{path}/#{reminder.id}",
              params: { conversation_reminder: { remind_at: 3.hours.from_now.iso8601 } },
              headers: creator.create_new_auth_token, as: :json

        expect(response).to have_http_status(:ok)
        body = response.parsed_body
        expect(body['status']).to eq('scheduled')
        expect(body['notified_at']).to be_nil
        reminder.reload
        expect(reminder).to be_scheduled
        expect(reminder.notified_at).to be_nil
        expect(reminder.armed_at).to eq(Time.current)
      end
    end

    it 'does not edit a completed reminder' do
      reminder.update!(status: :done, completed_at: Time.current)

      patch "#{path}/#{reminder.id}", params: { conversation_reminder: { note: 'Tarde demais' } },
                                      headers: creator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body.fetch('error')).to include('can no longer be changed')
    end
  end

  describe 'POST /reminders/:id/complete' do
    let(:reminder) { create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator) }

    it 'completes the reminder' do
      post "#{path}/#{reminder.id}/complete", headers: target.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['status']).to eq('done')
      expect(response.parsed_body['completed_at']).to be_present
      expect(reminder.reload).to be_done
      expect(reminder.completed_at).to be_present
    end

    it 'allows an administrator to complete' do
      post "#{path}/#{reminder.id}/complete", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(reminder.reload).to be_done
    end

    it 'does not allow another agent to complete' do
      post "#{path}/#{reminder.id}/complete", headers: teammate.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(reminder.reload).to be_scheduled
    end

    it 'does not complete an already cancelled reminder' do
      reminder.update!(status: :cancelled, cancelled_reason: 'no_access')

      post "#{path}/#{reminder.id}/complete", headers: creator.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(reminder.reload).to be_cancelled
    end
  end

  describe 'DELETE /reminders/:id' do
    let(:reminder) { create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator) }

    it 'deletes the reminder and its bell notification' do
      notification = create(:notification, account: account, user: target, primary_actor: conversation,
                                           secondary_actor: reminder, notification_type: :conversation_reminder)

      expect do
        delete "#{path}/#{reminder.id}", headers: creator.create_new_auth_token, as: :json
      end.to change(ConversationReminder, :count).by(-1)

      expect(response).to have_http_status(:ok)
      expect(Notification.exists?(notification.id)).to be(false)
    end

    it 'allows the target and an administrator to delete' do
      other = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator)
      delete "#{path}/#{other.id}", headers: target.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)

      third = create(:conversation_reminder, conversation: conversation, target_user: target, created_by: creator)
      delete "#{path}/#{third.id}", headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
    end

    it 'does not allow another agent to delete' do
      delete "#{path}/#{reminder.id}", headers: teammate.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(ConversationReminder.exists?(reminder.id)).to be(true)
    end
  end
end
