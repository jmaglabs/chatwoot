require 'rails_helper'

RSpec.describe 'Notifications API', type: :request do
  let(:account) { create(:account) }

  describe 'GET /api/v1/accounts/{account.id}/notifications' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/notifications"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }
      let!(:notification1) { create(:notification, account: account, user: admin) }
      let!(:notification2) { create(:notification, account: account, user: admin) }

      it 'returns all notifications' do
        get "/api/v1/accounts/#{account.id}/notifications",
            headers: admin.create_new_auth_token,
            as: :json

        response_json = response.parsed_body
        expect(response).to have_http_status(:success)
        expect(response.body).to include(notification1.notification_type)
        expect(response_json['data']['meta']['unread_count']).to eq 2
        expect(response_json['data']['meta']['count']).to eq 2
        # notification appear in descending order
        expect(response_json['data']['payload'].first['id']).to eq notification2.id
        expect(response_json['data']['payload'].first['primary_actor']).not_to be_nil
      end
    end

    context 'with the filters of the Caixa de Entrada' do
      let(:admin) { create(:user, account: account, role: :administrator) }
      let(:email_inbox) { create(:inbox, account: account, channel: create(:channel_email, account: account)) }
      let(:email_conversation) { create(:conversation, account: account, inbox: email_inbox) }
      let!(:email_notification) { create(:notification, account: account, user: admin, primary_actor: email_conversation) }

      before { create(:notification, account: account, user: admin) }

      it 'returns only the emails and keeps the unread count of everything' do
        get "/api/v1/accounts/#{account.id}/notifications",
            headers: admin.create_new_auth_token,
            params: { channel: 'email' }

        data = response.parsed_body['data']
        expect(data['payload'].pluck('id')).to contain_exactly(email_notification.id)
        expect(data['meta']['count']).to eq 1
        expect(data['meta']['unread_count']).to eq 2
      end

      it 'flags the conversations with a follow-up step due today' do
        flow = create(:crm_followup_flow, account: account)
        create(:crm_followup_run, flow: flow, conversation: email_conversation, status: :waiting, wake_at: Time.current)

        get "/api/v1/accounts/#{account.id}/notifications",
            headers: admin.create_new_auth_token,
            params: { reasons: ['followup_today'] }

        payload = response.parsed_body['data']['payload']
        expect(payload.pluck('id')).to contain_exactly(email_notification.id)
        expect(payload.first['followup_today']).to be(true)
      end

      it 'flags the conversations the AI passed to a person' do
        CrmAiHandoff.create!(account: account, conversation: email_conversation, reason: 'customer_asked')

        get "/api/v1/accounts/#{account.id}/notifications",
            headers: admin.create_new_auth_token,
            params: { reasons: ['ai_handoff'] }

        payload = response.parsed_body['data']['payload']
        expect(payload.pluck('id')).to contain_exactly(email_notification.id)
        expect(payload.first['ai_handoff']).to be(true)
        expect(payload.first['primary_actor']['channel']).to eq('Channel::Email')
      end
    end

    context 'when an agent can no longer access a conversation' do
      let(:agent) { create(:user, account: account, role: :agent) }
      let(:inbox) { create(:inbox, account: account) }
      let(:other_inbox) { create(:inbox, account: account) }
      let!(:notification) do
        create(:notification, account: account, user: agent, primary_actor: create(:conversation, account: account, inbox: inbox))
      end
      let!(:other_notification) do
        create(:notification, account: account, user: agent, primary_actor: create(:conversation, account: account, inbox: other_inbox))
      end

      before do
        create(:inbox_member, user: agent, inbox: inbox)
        create(:inbox_member, user: agent, inbox: other_inbox).destroy!
      end

      it 'keeps the notification in the list and counts' do
        get "/api/v1/accounts/#{account.id}/notifications",
            headers: agent.create_new_auth_token,
            as: :json

        response_json = response.parsed_body
        expect(response).to have_http_status(:success)
        expect(response_json['data']['payload'].pluck('id')).to contain_exactly(notification.id, other_notification.id)
        expect(response_json['data']['meta']['unread_count']).to eq 2
        expect(response_json['data']['meta']['count']).to eq 2
      end

      it 'returns conversation data only for the conversation the agent can access' do
        get "/api/v1/accounts/#{account.id}/notifications",
            headers: agent.create_new_auth_token,
            as: :json

        payload = response.parsed_body['data']['payload'].index_by { |item| item['id'] }
        expect(payload[notification.id]['available']).to be(true)
        expect(payload[notification.id]['primary_actor']['id']).to eq(notification.primary_actor.display_id)
        expect(payload[notification.id]).to include('push_message_title', 'push_message_body', 'user', 'meta')

        expect(payload[other_notification.id]).to include(
          'available' => false,
          'primary_actor_type' => 'Conversation',
          'primary_actor_id' => other_notification.primary_actor_id
        )
        expect(payload[other_notification.id].keys).not_to include(
          'primary_actor', 'push_message_title', 'push_message_body', 'secondary_actor', 'user', 'meta'
        )
      end

      it 'includes the notification in the unread count' do
        get "/api/v1/accounts/#{account.id}/notifications/unread_count",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response.parsed_body).to eq 2
      end

      it 'does not update, snooze or mark the notification as unread' do
        other_notification.update!(read_at: 1.day.ago)
        original_read_at = other_notification.reload.read_at

        patch "/api/v1/accounts/#{account.id}/notifications/#{other_notification.id}",
              headers: agent.create_new_auth_token,
              as: :json
        expect(response).to have_http_status(:not_found)

        post "/api/v1/accounts/#{account.id}/notifications/#{other_notification.id}/snooze",
             headers: agent.create_new_auth_token,
             params: { snoozed_until: DateTime.now.utc + 1.day },
             as: :json
        expect(response).to have_http_status(:not_found)

        post "/api/v1/accounts/#{account.id}/notifications/#{other_notification.id}/unread",
             headers: agent.create_new_auth_token,
             as: :json
        expect(response).to have_http_status(:not_found)

        other_notification.reload
        expect(other_notification.read_at).to eq(original_read_at)
        expect(other_notification.snoozed_until).to be_nil
      end

      it 'deletes the notification' do
        delete "/api/v1/accounts/#{account.id}/notifications/#{other_notification.id}",
               headers: agent.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(Notification.exists?(other_notification.id)).to be(false)
      end

      it 'does not mark notifications as read for the conversation' do
        post "/api/v1/accounts/#{account.id}/notifications/read_all",
             headers: agent.create_new_auth_token,
             params: { primary_actor_id: other_notification.primary_actor_id, primary_actor_type: 'Conversation' },
             as: :json

        expect(response).to have_http_status(:not_found)
        expect(notification.reload.read_at).to be_nil
        expect(other_notification.reload.read_at).to be_nil
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/notifications/read_all' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:notification1) { create(:notification, account: account, user: admin) }
    let!(:notification2) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/notifications/read_all"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'updates all the notifications read at' do
        post "/api/v1/accounts/#{account.id}/notifications/read_all",
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(notification1.reload.read_at).not_to eq('')
        expect(notification2.reload.read_at).not_to eq('')
      end

      it 'updates only the notifications read at for primary actor when param is passed' do
        post "/api/v1/accounts/#{account.id}/notifications/read_all",
             headers: admin.create_new_auth_token,
             params: {
               primary_actor_id: notification1.primary_actor_id,
               primary_actor_type: notification1.primary_actor_type
             },
             as: :json

        expect(response).to have_http_status(:success)
        expect(notification1.reload.read_at).not_to eq('')
        expect(notification2.reload.read_at).to be_nil
      end

      it 'does not mark notifications as read for a conversation from another account' do
        other_conversation = create(:conversation, account: create(:account))

        post "/api/v1/accounts/#{account.id}/notifications/read_all",
             headers: admin.create_new_auth_token,
             params: { primary_actor_id: other_conversation.id, primary_actor_type: 'Conversation' },
             as: :json

        expect(response).to have_http_status(:not_found)
        expect(notification1.reload.read_at).to be_nil
        expect(notification2.reload.read_at).to be_nil
      end
    end
  end

  describe 'PATCH /api/v1/accounts/{account.id}/notifications/:id' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:notification) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        put "/api/v1/accounts/#{account.id}/notifications/#{notification.id}",
            params: { read_at: true }

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'updates the notification read at' do
        patch "/api/v1/accounts/#{account.id}/notifications/#{notification.id}",
              headers: admin.create_new_auth_token,
              params: { read_at: true },
              as: :json

        expect(response).to have_http_status(:success)
        expect(notification.reload.read_at).not_to eq('')
      end

      it 'does not update a notification reached via a different account that the user belongs to' do
        other_account = create(:account)
        create(:account_user, account: other_account, user: admin, role: :administrator)
        original_read_at = notification.read_at

        patch "/api/v1/accounts/#{other_account.id}/notifications/#{notification.id}",
              headers: admin.create_new_auth_token,
              params: { read_at: true },
              as: :json

        expect(response).to have_http_status(:not_found)
        expect(notification.reload.read_at).to eq(original_read_at)
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/notifications/unread_count' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/notifications/unread_count"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'returns notifications unread count' do
        2.times.each { create(:notification, account: account, user: admin) }
        get "/api/v1/accounts/#{account.id}/notifications/unread_count",
            headers: admin.create_new_auth_token,
            as: :json

        response_json = response.parsed_body
        expect(response).to have_http_status(:success)
        expect(response_json).to eq 2
      end
    end
  end

  describe 'GET /api/v1/accounts/{account.id}/notifications/summary' do
    it 'returns unauthorized for an unauthenticated user' do
      get "/api/v1/accounts/#{account.id}/notifications/summary"

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns the numbers of the panel of the Caixa de Entrada' do
      admin = create(:user, account: account, role: :administrator)
      create(:notification, account: account, user: admin, notification_type: :conversation_mention)

      get "/api/v1/accounts/#{account.id}/notifications/summary",
          headers: admin.create_new_auth_token,
          params: { timezone: 'America/Sao_Paulo' }

      expect(response).to have_http_status(:success)
      body = response.parsed_body
      expect(body['unread']).to eq('total' => 1, 'conversations' => 1, 'emails' => 0, 'mentions' => 1)
      expect(body.keys).to contain_exactly('unread', 'assigned_to_me', 'waiting', 'followups_today', 'volume',
                                           'whatsapp_window', 'missed_calls', 'ai_alerts', 'ai_failures')
      expect(body['volume'].keys).to contain_exactly('last_24h', 'last_7d')
    end
  end

  describe 'DELETE /api/v1/accounts/{account.id}/notifications/:id' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:notification) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        delete "/api/v1/accounts/#{account.id}/notifications/#{notification.id}"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'deletes the notification' do
        delete "/api/v1/accounts/#{account.id}/notifications/#{notification.id}",
               headers: admin.create_new_auth_token,
               as: :json

        expect(response).to have_http_status(:success)
        expect(Notification.count).to eq(0)
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/notifications/:id/snooze' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:notification) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/notifications/#{notification.id}/snooze",
             params: { snoozed_until: DateTime.now.utc + 1.day }

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'updates the notification snoozed until' do
        post "/api/v1/accounts/#{account.id}/notifications/#{notification.id}/snooze",
             headers: admin.create_new_auth_token,
             params: { snoozed_until: DateTime.now.utc + 1.day },
             as: :json

        expect(response).to have_http_status(:success)
        expect(notification.reload.snoozed_until).not_to eq('')
        expect(notification.reload.meta['last_snoozed_at']).to be_nil
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/notifications/:id/unread' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:notification) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/notifications/#{notification.id}/unread"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'updates the notification read at' do
        post "/api/v1/accounts/#{account.id}/notifications/#{notification.id}/unread",
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
        expect(notification.reload.read_at).to be_nil
      end
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/notifications/bulk_update' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let!(:first) { create(:notification, account: account, user: admin) }
    let!(:second) { create(:notification, account: account, user: admin) }
    let(:other_user) { create(:user, account: account, role: :administrator) }
    let!(:not_mine) { create(:notification, account: account, user: other_user) }
    let(:url) { "/api/v1/accounts/#{account.id}/notifications/bulk_update" }

    it 'returns unauthorized for an unauthenticated user' do
      post url, params: { ids: [first.id], bulk_action: 'read' }

      expect(response).to have_http_status(:unauthorized)
    end

    it 'marks only the selected notifications of the user as read' do
      post url, headers: admin.create_new_auth_token, params: { ids: [first.id, second.id, not_mine.id], bulk_action: 'read' }, as: :json

      expect(response).to have_http_status(:success)
      expect(response.parsed_body['ids']).to contain_exactly(first.id, second.id)
      expect(response.parsed_body['unread_count']).to eq 0
      expect([first.reload.read_at, second.reload.read_at]).to all(be_present)
      expect(not_mine.reload.read_at).to be_nil
    end

    it 'marks notifications as unread' do
      first.update!(read_at: Time.current)

      post url, headers: admin.create_new_auth_token, params: { ids: [first.id], bulk_action: 'unread' }, as: :json

      expect(first.reload.read_at).to be_nil
    end

    it 'deletes the selected notifications of the user only' do
      post url, headers: admin.create_new_auth_token, params: { ids: [first.id, not_mine.id], bulk_action: 'delete' }, as: :json

      expect(Notification.exists?(first.id)).to be(false)
      expect(Notification.exists?(second.id)).to be(true)
      expect(Notification.exists?(not_mine.id)).to be(true)
    end

    it 'skips conversations the agent can no longer access when marking as read' do
      agent = create(:user, account: account, role: :agent)
      hidden = create(:notification, account: account, user: agent, primary_actor: create(:conversation, account: account))

      post url, headers: agent.create_new_auth_token, params: { ids: [hidden.id], bulk_action: 'read' }, as: :json

      expect(response.parsed_body['ids']).to eq []
      expect(hidden.reload.read_at).to be_nil
    end

    it 'rejects an unknown action' do
      post url, headers: admin.create_new_auth_token, params: { ids: [first.id], bulk_action: 'snooze' }, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
    end
  end

  describe 'POST /api/v1/accounts/{account.id}/notifications/destroy_all' do
    let(:admin) { create(:user, account: account, role: :administrator) }
    let(:notification1) { create(:notification, account: account, user: admin) }
    let(:notification2) { create(:notification, account: account, user: admin) }

    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        post "/api/v1/accounts/#{account.id}/notifications/destroy_all"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:admin) { create(:user, account: account, role: :administrator) }

      it 'deletes all the read notifications' do
        expect(Notification::DeleteNotificationJob).to receive(:perform_later).with(admin, account, type: :read)

        post "/api/v1/accounts/#{account.id}/notifications/destroy_all",
             headers: admin.create_new_auth_token,
             params: { type: 'read' },
             as: :json

        expect(response).to have_http_status(:success)
      end

      it 'deletes all the notifications' do
        expect(Notification::DeleteNotificationJob).to receive(:perform_later).with(admin, account, type: :all)

        post "/api/v1/accounts/#{account.id}/notifications/destroy_all",
             headers: admin.create_new_auth_token,
             as: :json

        expect(response).to have_http_status(:success)
      end
    end
  end
end
