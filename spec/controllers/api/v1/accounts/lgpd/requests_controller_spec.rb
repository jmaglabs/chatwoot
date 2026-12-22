require 'rails_helper'

RSpec.describe 'LGPD requests API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:url) { "/api/v1/accounts/#{account.id}/lgpd/requests" }

  it 'creates, lists and closes a request', :aggregate_failures do
    contact = create(:contact, account: account, name: 'Ana Fictícia')

    post url, params: { lgpd_request: { kind: 'access', received_on: '2026-12-18', contact_id: contact.id, notes: 'Por e-mail' } },
              headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:created)
    expect(response.parsed_body).to include('due_on' => '2027-01-02', 'status' => 'open')
    expect(response.parsed_body['contact']).to include('name' => 'Ana Fictícia', 'anonymized' => false)

    id = response.parsed_body['id']
    patch "#{url}/#{id}", params: { lgpd_request: { status: 'done' } }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['closed_at']).to be_present

    get url, headers: admin.create_new_auth_token
    expect(response.parsed_body).to include('open_count' => 0)
    expect(response.parsed_body['payload'].pluck('id')).to eq([id])
  end

  it 'refuses a contact of another account, and requests of another account', :aggregate_failures do
    post url, params: { lgpd_request: { kind: 'access', contact_id: create(:contact).id } }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)

    other = LgpdRequest.create!(account: create(:account), kind: 'access', received_on: Time.zone.today)
    patch "#{url}/#{other.id}", params: { lgpd_request: { status: 'done' } }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'accepts the other requests of Art. 18 and counts the days in the time zone of the person', :aggregate_failures do
    travel_to Time.zone.parse('2026-12-21 01:30:00 UTC') do # 20/12 22:30 in Brasília
      %w[confirmation sharing_info consent_revocation].each do |kind|
        post url, params: { lgpd_request: { kind: kind, received_on: '2026-12-20' } }, headers: admin.create_new_auth_token, as: :json
        expect(response).to have_http_status(:created)
      end

      get url, params: { timezone: 'America/Sao_Paulo' }, headers: admin.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('days_left')).to all(eq(15))

      get url, headers: admin.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('days_left')).to all(eq(14))

      account.update!(reporting_timezone: 'America/Sao_Paulo')
      get url, params: { timezone: 'Not/AZone' }, headers: admin.create_new_auth_token
      expect(response.parsed_body['payload'].pluck('days_left')).to all(eq(15))
    end
  end

  it 'is for administrators only' do
    get url, headers: create(:user, account: account, role: :agent).create_new_auth_token

    expect(response).to have_http_status(:unauthorized)
  end
end
