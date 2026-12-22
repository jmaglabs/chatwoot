require 'rails_helper'

RSpec.describe 'CRM AI team agents API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_team_agents" }

  it 'lists every agent with the defaults and what the person may ask' do
    get path, headers: agent.create_new_auth_token

    expect(response).to have_http_status(:ok)
    payload = response.parsed_body['payload']
    expect(payload.pluck('kind')).to eq(CrmAiTeamAgent::KINDS)
    expect(payload.first).to include('kind' => 'analyst', 'enabled' => true, 'autonomy' => 'suggest', 'available' => true,
                                     'allowed' => false, 'acts' => false)
    expect(payload.second).to include('kind' => 'prospector', 'available' => true)
    expect(payload.third).to include('kind' => 'qualifier', 'available' => true)
    expect(payload.fifth).to include('kind' => 'organizer', 'available' => true, 'acts' => false, 'suggests' => true)
    expect(response.parsed_body).to have_key('ai_ready')
  end

  it 'lets administrators switch an agent and set its autonomy and limits' do
    patch "#{path}/prospector", params: { enabled: false, autonomy: 'limited', daily_limit: 5, monthly_limit: 50,
                                          business_hours_only: false },
                                headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    expect(CrmAiTeamAgent.find_by(account: account, kind: 'prospector'))
      .to have_attributes(enabled: false, autonomy: 'limited', daily_limit: 5, monthly_limit: 50, business_hours_only: false)
  end

  it 'keeps a read-only agent on suggest and refuses wrong values' do
    patch "#{path}/analyst", params: { autonomy: 'auto' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['autonomy']).to eq('suggest')

    patch "#{path}/prospector", params: { autonomy: 'everything' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_content)

    patch "#{path}/nobody", params: { enabled: false }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'is changed by administrators only' do
    patch "#{path}/analyst", params: { enabled: false }, headers: agent.create_new_auth_token, as: :json

    expect(response).to have_http_status(:unauthorized)
    expect(CrmAiTeamAgent.count).to eq(0)
  end
end
