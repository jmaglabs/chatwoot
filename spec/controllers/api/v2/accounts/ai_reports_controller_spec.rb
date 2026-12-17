require 'rails_helper'

RSpec.describe 'Api::V2::Accounts::AiReports', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v2/accounts/#{account.id}/ai_report" }

  it 'asks for a sign-in' do
    get path
    expect(response).to have_http_status(:unauthorized)
  end

  it 'is closed to agents' do
    get path, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'returns the AI numbers of the account to administrators' do
    luna = create(:crm_ai_agent, account: account, name: 'Luna')
    conversation = create(:conversation, account: account)
    create(:crm_outbound_message, conversation: conversation, source_type: 'ai_agent', source_id: 1, status: :sent,
                                  sent_at: 1.hour.ago, sender: luna.agent_bot)
    create(:crm_ai_handoff, account: account, conversation: conversation, crm_ai_agent_id: luna.id)
    create(:crm_ai_handoff)

    get path, params: { days: 7, time_zone: 'America/Sao_Paulo' }, headers: admin.create_new_auth_token, as: :json

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['days']).to eq(7)
    expect(body['totals']['conversations']).to eq(1)
    expect(body['handoffs']['total']).to eq(1)
    expect(body['agents'].pluck('name')).to eq(['Luna'])
    expect(body['daily'].size).to eq(7)
  end
end
