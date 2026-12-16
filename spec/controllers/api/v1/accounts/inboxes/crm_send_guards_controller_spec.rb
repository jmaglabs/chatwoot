require 'rails_helper'

RSpec.describe 'Inbox CRM send guard API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:url) { "/api/v1/accounts/#{account.id}/inboxes/#{inbox.id}/crm_send_guard" }

  before { create(:inbox_member, user: agent, inbox: inbox) }

  describe 'GET' do
    it 'shows the defaults when the inbox has no guard yet' do
      get url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include(
        'id' => nil, 'inbox_id' => inbox.id, 'enabled' => false, 'window_days' => [0, 1, 2, 3, 4, 5, 6],
        'max_bubble_chars' => nil, 'effective_timezone' => 'America/Sao_Paulo'
      )
      expect(CrmSendGuard.count).to eq(0)
    end

    it 'shows the saved guard' do
      create(:crm_send_guard, inbox: inbox, hourly_cap: 20, window_start: '08:00', window_end: '18:00')

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body).to include('enabled' => true, 'hourly_cap' => 20, 'window_start' => '08:00', 'timezone' => 'UTC')
    end

    it 'is only for administrators' do
      get url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'needs a signed in user' do
      get url, as: :json

      expect(response).to have_http_status(:unauthorized)
    end

    it 'returns not found for an inbox of another account' do
      other_inbox = create(:inbox)

      get "/api/v1/accounts/#{account.id}/inboxes/#{other_inbox.id}/crm_send_guard", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'does not let an admin of another account in' do
      outsider = create(:user, account: create(:account), role: :administrator)

      get url, headers: outsider.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'PATCH' do
    let(:params) do
      {
        crm_send_guard: {
          enabled: true, min_interval_seconds: 30, random_delay_min_seconds: 2, random_delay_max_seconds: 8,
          window_start: '22:00', window_end: '06:00', window_days: [1, 2, 3], timezone: 'America/Sao_Paulo',
          hourly_cap: 30, daily_cap: '', max_bubble_chars: 300
        }
      }
    end

    it 'creates the guard on the first save and updates it later' do
      patch url, params: params, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      guard = inbox.reload.crm_send_guard
      expect(guard).to have_attributes(
        enabled: true, min_interval_seconds: 30, random_delay_max_seconds: 8, window_start: '22:00', window_end: '06:00',
        window_days: [1, 2, 3], timezone: 'America/Sao_Paulo', hourly_cap: 30, daily_cap: nil, max_bubble_chars: 300, account_id: account.id
      )
      expect(response.parsed_body).to include('id' => guard.id, 'enabled' => true)

      patch url, params: { crm_send_guard: { enabled: false } }, headers: admin.create_new_auth_token, as: :json

      expect(guard.reload.enabled).to be(false)
      expect(CrmSendGuard.count).to eq(1)
    end

    it 'explains invalid values' do
      patch url, params: { crm_send_guard: { random_delay_min_seconds: 20, random_delay_max_seconds: 10, max_bubble_chars: 10 } },
                 headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['message']).to include(I18n.t('crm_send_guards.errors.random_delay_order'))
      expect(response.parsed_body['attributes']).to include('random_delay_max_seconds', 'max_bubble_chars')
    end

    it 'is only for administrators' do
      patch url, params: params, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
      expect(CrmSendGuard.count).to eq(0)
    end

    it 'returns not found for an inbox of another account' do
      other_inbox = create(:inbox)

      patch "/api/v1/accounts/#{account.id}/inboxes/#{other_inbox.id}/crm_send_guard",
            params: params, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
      expect(CrmSendGuard.count).to eq(0)
    end
  end
end
