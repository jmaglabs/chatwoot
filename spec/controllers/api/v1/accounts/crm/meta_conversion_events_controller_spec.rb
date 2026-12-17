require 'rails_helper'

RSpec.describe 'CRM Meta Conversions API send history', type: :request do
  include_context 'with the Meta CAPI module on'

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:url) { "/api/v1/accounts/#{account.id}/crm/meta_connection/events" }

  describe 'GET' do
    it 'lists the events of the account, newest first, without the click id or the phone' do
      contact = create(:contact, account: account, name: 'Cliente Teste', phone_number: '+5511999990000')
      older = create(:crm_conversion_event, account: account, contact: contact, status: 'sent', created_at: 1.hour.ago)
      newer = create(:crm_conversion_event, account: account, status: 'failed', error_message: 'Invalid parameter')
      create(:crm_conversion_event, account: create(:account))

      get url, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload'].pluck('id')).to eq([newer.id, older.id])
      expect(response.parsed_body['payload'].first).to include('status' => 'failed', 'error_message' => 'Invalid parameter', 'can_retry' => true)
      expect(response.parsed_body['payload'].last['contact']).to eq('id' => contact.id, 'name' => 'Cliente Teste')
      expect(response.parsed_body['meta']).to include('total' => 2, 'page' => 1)
      expect(response.body).not_to include('FAKE-CLID-123')
      expect(response.body).not_to include('5511999990000')
    end

    it 'filters by status and event' do
      create(:crm_conversion_event, account: account, status: 'sent')
      wanted = create(:crm_conversion_event, account: account, status: 'failed', meta_event: 'QualifiedLead')
      create(:crm_conversion_event, account: account, status: 'failed', meta_event: 'LeadSubmitted')

      get url, params: { status: 'failed', meta_event: 'QualifiedLead' }, headers: admin.create_new_auth_token

      expect(response.parsed_body['payload'].pluck('id')).to eq([wanted.id])
    end

    it 'is only for administrators' do
      get url, headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  describe 'POST resend' do
    it 'queues a failed event again' do
      event = create(:crm_conversion_event, account: account, status: 'failed', retryable: false)

      expect { post "#{url}/#{event.id}/resend", headers: admin.create_new_auth_token, as: :json }
        .to have_enqueued_job(MetaCapi::SendJob).with(event.id)

      expect(response).to have_http_status(:ok)
      expect(event.reload.status).to eq('pending')
    end

    it 'refuses a sent event' do
      event = create(:crm_conversion_event, account: account, status: 'sent')

      post "#{url}/#{event.id}/resend", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unprocessable_entity)
      expect(event.reload.status).to eq('sent')
    end

    it 'does not touch an event of another account' do
      event = create(:crm_conversion_event, account: create(:account), status: 'failed')

      post "#{url}/#{event.id}/resend", headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:not_found)
    end

    it 'is only for administrators' do
      event = create(:crm_conversion_event, account: account, status: 'failed')

      post "#{url}/#{event.id}/resend", headers: agent.create_new_auth_token, as: :json

      expect(response).to have_http_status(:unauthorized)
    end
  end

  it 'shows the summary and the alert on the Meta page' do
    create(:crm_meta_connection, :configured, account: account, alert_kind: 'silence', alert_message: '2 events did not reach Meta.',
                                              alerted_at: Time.current)
    create(:crm_conversion_event, account: account, status: 'failed')

    get "/api/v1/accounts/#{account.id}/crm/meta_connection", headers: admin.create_new_auth_token, as: :json

    expect(response.parsed_body['summary']).to include('failed_24h' => 1, 'sent_24h' => 0, 'last_sent_at' => nil)
    expect(response.parsed_body['alert']).to include('kind' => 'silence', 'message' => '2 events did not reach Meta.')
  end
end
