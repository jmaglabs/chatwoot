require 'rails_helper'

RSpec.describe 'CRM AI budget alerts API', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Bia') }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:month) { Crm::Ai::Budget.current_month(account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_budget_alerts" }

  def budget_alert(percent: 80, on: account, month_of: month)
    CrmAiBudgetAlert.create!(account: on, percent: percent, month: month_of, budget_cents: 2_500, spent_cents: 2_000.5)
  end

  def get_json(url, user: admin, **params)
    get url, params: params, headers: user.create_new_auth_token
    response.parsed_body
  end

  it 'lists and counts the alerts of this month nobody saw yet' do
    alert = budget_alert
    budget_alert(month_of: month - 1.month)
    budget_alert(percent: 100).acknowledge!(admin)
    budget_alert(on: create(:account))

    expect(get_json(path)['payload']).to contain_exactly(
      include('id' => alert.id, 'status' => 'open', 'percent' => 80, 'budget_cents' => 2_500, 'spent_cents' => 2_000.5,
              'month' => month.iso8601, 'acknowledged_by_name' => nil)
    )
    expect(get_json("#{path}/summary")).to eq('open' => 1)
  end

  it 'keeps in the history the ones seen and the ones of other months' do
    budget_alert
    old = budget_alert(month_of: month - 1.month)
    seen = budget_alert(percent: 100).tap { |alert| alert.acknowledge!(admin) }

    payload = get_json(path, status: 'released')['payload']

    expect(payload.pluck('id', 'status')).to contain_exactly([old.id, 'released'], [seen.id, 'released'])
    expect(payload.find { |row| row['id'] == seen.id }).to include('acknowledged_by_name' => 'Bia')
  end

  it 'closes an alert once, keeping who saw it first' do
    alert = budget_alert
    post "#{path}/#{alert.id}/acknowledge", headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload']).to include('status' => 'released', 'acknowledged_by_name' => 'Bia')

    post "#{path}/#{alert.id}/acknowledge", headers: create(:user, account: account, role: :administrator).create_new_auth_token
    expect(alert.reload.acknowledged_by).to eq(admin)
  end

  it 'is only for the administrators of the account' do
    alert = budget_alert
    get_json(path, user: agent)
    expect(response).to have_http_status(:unauthorized)

    post "#{path}/#{alert.id}/acknowledge", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    expect(alert.reload.acknowledged_at).to be_nil

    foreign = budget_alert(on: create(:account))
    post "#{path}/#{foreign.id}/acknowledge", headers: admin.create_new_auth_token
    expect(response).to have_http_status(:not_found)
  end

  it 'tells only the administrators, live' do
    agent
    admin
    budget_alert

    expect(ActionCableBroadcastJob).to have_been_enqueued
      .with([admin.pubsub_token], 'crm.ai_budget_alert.updated', hash_including(account_id: account.id, created: true))
  end
end
