require 'rails_helper'

RSpec.describe 'CRM AI background runs API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:other_admin) { create(:user, account: create(:account), role: :administrator) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_background_runs" }

  it 'lists the AI work of the account that is not a customer reply, with counts only' do
    run = create(:crm_ai_background_run, account: account, items_processed: 42, items_created: 3, started_at: 1.hour.ago,
                                         finished_at: 1.hour.ago + 2.minutes)
    create(:crm_ai_usage, account: account, feature: 'reply_suggestion', created_at: 2.hours.ago)
    create(:crm_ai_usage, account: account, feature: 'agent')
    create(:crm_ai_background_run)

    get path, headers: admin.create_new_auth_token

    expect(response).to have_http_status(:ok)
    body = response.parsed_body
    expect(body['payload'].pluck('kind')).to eq(%w[self_learning reply_suggestion])
    expect(body['payload'].first).to include('key' => "run-#{run.id}", 'status' => 'ok', 'items_processed' => 42,
                                             'items_created' => 3, 'duration_seconds' => 120, 'grouped' => false)
    expect(body['payload'].first['started_at']).to eq(run.started_at.iso8601)
    expect(body['payload'].second).to include('grouped' => true, 'calls' => 1)
    expect(body['meta']).to eq('kinds' => %w[reply_suggestion self_learning], 'timezone' => 'America/Sao_Paulo')
    expect(body['payload'].flat_map(&:keys).uniq).not_to include('content', 'prompt', 'title')
  end

  it 'sends how many conversations got no rating and why' do
    without = { 'no_customer' => 4, 'not_applicable' => 1, 'errors' => 2, 'error_reasons' => { 'truncated' => 2 } }
    create(:crm_ai_background_run, account: account, started_at: 1.hour.ago, details: without)
    create(:crm_ai_usage, account: account, feature: 'reply_suggestion', created_at: 2.hours.ago)

    get path, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].pluck('without_score')).to eq([without, {}])
  end

  it 'sends why a run stopped and how many conversations it could not read' do
    create(:crm_ai_background_run, account: account, started_at: 1.hour.ago,
                                   details: { 'failed' => 10, 'stopped' => 1, 'stopped_no_answer' => 1 })
    create(:crm_ai_usage, account: account, feature: 'reply_suggestion', created_at: 2.hours.ago)

    get path, headers: admin.create_new_auth_token

    expect(response.parsed_body['payload'].map { |row| row.slice('stopped', 'failed', 'failure_code') }).to eq(
      [{ 'stopped' => 'no_answer', 'failed' => 10, 'failure_code' => nil }, { 'stopped' => nil, 'failed' => 0, 'failure_code' => nil }]
    )
  end

  it 'filters by kind and day' do
    create(:crm_ai_background_run, account: account, kind: 'instruction_coach', started_at: 1.hour.ago)
    create(:crm_ai_background_run, account: account, started_at: 3.days.ago)

    get path, params: { kind: 'instruction_coach' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('kind')).to eq(['instruction_coach'])

    day = 3.days.ago.in_time_zone('America/Sao_Paulo').to_date.iso8601
    get path, params: { date: day }, headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pluck('kind')).to eq(['self_learning'])
  end

  it 'is only for administrators of the account' do
    [agent.create_new_auth_token, other_admin.create_new_auth_token, {}].each do |headers|
      get path, headers: headers
      expect(response).to have_http_status(:unauthorized)
    end
  end
end
