require 'rails_helper'

RSpec.describe 'Api::V2::Accounts::SalesReports', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v2/accounts/#{account.id}/sales_report" }

  it 'asks for a sign-in' do
    get path
    expect(response).to have_http_status(:unauthorized)
  end

  it 'is closed to agents' do
    get path, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'returns the sales numbers of the account to administrators' do
    funnel = create(:crm_funnel, :with_stages, account: account)
    create(:crm_task, account: account, funnel: funnel)
    create(:crm_lead_mark, account: account)
    other = create(:crm_funnel, :with_stages)
    create(:crm_task, account: other.account, funnel: other)

    get path, params: { days: 7, time_zone: 'America/Sao_Paulo' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['days']).to eq(7)
    expect(body['totals']['created']).to eq(1)
    expect(body['funnels'].pluck('id')).to eq([funnel.id])
    expect(body['leads']['total']).to eq(1)
    expect(body['daily'].size).to eq(7)
  end
end
