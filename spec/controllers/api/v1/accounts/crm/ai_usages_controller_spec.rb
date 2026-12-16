require 'rails_helper'

RSpec.describe 'CRM AI usages API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_admin) { create(:user, account: create(:account), role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_usages" }

  it 'lists the latest calls of the account only' do
    conversation = create(:conversation, account: account)
    older = create(:crm_ai_usage, account: account, created_at: 2.hours.ago)
    latest = create(:crm_ai_usage, account: account, feature: 'router', status: 'error', error_code: 'timeout',
                                   conversation: conversation, cost_cents: 0.123456)
    create(:crm_ai_usage)

    get path, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['payload'].pluck('id')).to eq([latest.id, older.id])
    expect(body['payload'].first).to include('feature' => 'router', 'status' => 'error', 'error_code' => 'timeout',
                                             'conversation_id' => conversation.display_id, 'cost_cents' => 0.123456)
    expect(body['payload'].first.keys).not_to include('prompt', 'response', 'content')
    expect(body['meta']).to eq('current_page' => 1, 'next_page' => nil)
  end

  it 'pages 50 rows at a time' do
    create_list(:crm_ai_usage, 51, account: account)

    get path, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].size).to eq(50)
    expect(response.parsed_body['meta']['next_page']).to eq(2)

    get path, params: { page: 2 }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].size).to eq(1)
    expect(response.parsed_body['meta']).to eq('current_page' => 2, 'next_page' => nil)
  end

  it 'filters by feature and by month in the account time zone' do
    december = create(:crm_ai_usage, account: account, feature: 'agent', created_at: Time.utc(2026, 12, 1, 4))
    # 2026-12-01 01:00 UTC is still November in Sao Paulo.
    november = create(:crm_ai_usage, account: account, feature: 'agent', created_at: Time.utc(2026, 12, 1, 1))
    router = create(:crm_ai_usage, account: account, feature: 'router', created_at: Time.utc(2026, 12, 2))

    get path, params: { month: '2026-12' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to contain_exactly(december.id, router.id)

    get path, params: { month: '2026-11', feature: 'agent' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([november.id])

    get path, params: { feature: 'router' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('id')).to eq([router.id])

    get path, params: { month: 'bad' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].size).to eq(3)
  end

  it 'is only for administrators of the account' do
    create(:crm_ai_usage, account: account)

    [agent.create_new_auth_token, other_admin.create_new_auth_token, {}].each do |headers|
      get path, headers: headers
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
