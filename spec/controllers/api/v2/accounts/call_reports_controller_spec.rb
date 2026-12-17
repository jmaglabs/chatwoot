require 'rails_helper'

RSpec.describe 'Api::V2::Accounts::CallReports', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v2/accounts/#{account.id}/call_report" }

  it 'asks for a sign-in' do
    get path
    expect(response).to have_http_status(:unauthorized)
  end

  it 'is closed to agents' do
    get path, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'returns the calls of the account to administrators' do
    inbox = create(:inbox, account: account)
    WhatsappVoiceCall.create!(account: account, inbox: inbox, provider_call_id: 'wacid.report', status: 'missed')
    other = create(:inbox)
    WhatsappVoiceCall.create!(account: other.account, inbox: other, provider_call_id: 'wacid.other', status: 'missed')

    get path, params: { days: 30, time_zone: 'America/Sao_Paulo' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['ever']).to be(true)
    expect(body['totals']).to include('calls' => 1, 'missed' => 1)
    expect(body['daily'].size).to eq(30)
  end
end
