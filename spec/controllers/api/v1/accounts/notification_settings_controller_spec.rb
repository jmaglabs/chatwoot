require 'rails_helper'

RSpec.describe 'Notification Settings API', type: :request do
  let(:account) { create(:account) }

  describe 'GET /api/v1/accounts/{account.id}/notification_settings' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        get "/api/v1/accounts/#{account.id}/notification_settings"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:agent) { create(:user, account: account, role: :agent) }

      it 'returns current user notification settings' do
        get "/api/v1/accounts/#{account.id}/notification_settings",
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        expect(json_response['user_id']).to eq(agent.id)
        expect(json_response['account_id']).to eq(account.id)
      end

      it 'creates the default settings when the member has none' do
        agent.notification_settings.where(account_id: account.id).destroy_all

        expect do
          get "/api/v1/accounts/#{account.id}/notification_settings",
              headers: agent.create_new_auth_token,
              as: :json
        end.to change { agent.notification_settings.where(account_id: account.id).count }.from(0).to(1)

        expect(response).to have_http_status(:success)
        expect(response.parsed_body['selected_email_flags']).to match_array(%w[email_conversation_assignment email_support_case_opened
                                                                               email_support_case_stale])
        expect(response.parsed_body['selected_push_flags']).to include('push_support_case_opened')
      end
    end
  end

  describe 'PUT /api/v1/accounts/{account.id}/notification_settings' do
    context 'when it is an unauthenticated user' do
      it 'returns unauthorized' do
        put "/api/v1/accounts/#{account.id}/notification_settings"

        expect(response).to have_http_status(:unauthorized)
      end
    end

    context 'when it is an authenticated user' do
      let(:agent) { create(:user, account: account, role: :agent) }

      it 'updates the email related notification flags' do
        put "/api/v1/accounts/#{account.id}/notification_settings",
            params: { notification_settings: { selected_email_flags: ['email_conversation_assignment'] } },
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        json_response = response.parsed_body
        agent.reload
        expect(json_response['user_id']).to eq(agent.id)
        expect(json_response['account_id']).to eq(account.id)
        expect(json_response['selected_email_flags']).to eq(['email_conversation_assignment'])
      end

      it 'saves the flags when the member had no settings yet' do
        agent.notification_settings.where(account_id: account.id).destroy_all

        put "/api/v1/accounts/#{account.id}/notification_settings",
            params: { notification_settings: { selected_email_flags: ['email_conversation_mention'], selected_push_flags: [] } },
            headers: agent.create_new_auth_token,
            as: :json

        expect(response).to have_http_status(:success)
        setting = agent.notification_settings.find_by(account_id: account.id)
        expect(setting.selected_email_flags).to eq([:email_conversation_mention])
        expect(setting.selected_push_flags).to eq([])
      end
    end
  end
end
