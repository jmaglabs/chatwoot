require 'rails_helper'

RSpec.describe 'CRM knowledge learning API', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/knowledge_learning" }
  let!(:setting) do
    create(:crm_ai_setting, :active, account: account, self_learning_enabled: true, self_learning_confirm_cents: 100)
  end

  before do
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(nil)
    allow(Crm::Ai::Pricing).to receive(:cost_cents).and_return(0.5)
  end

  def estimate(**params)
    get path, params: params, headers: admin.create_new_auth_token
    response.parsed_body
  end

  def start(**params)
    post path, params: { period: '7', confirmed: true }.merge(params), headers: admin.create_new_auth_token, as: :json
    response.parsed_body
  end

  it 'estimates a reading of the period and inbox, the last 30 days by default' do
    learning_conversation(account, at: 1.day.ago, inbox: inbox)
    learning_conversation(account, at: 20.days.ago, inbox: inbox)
    learning_conversation(account, at: 60.days.ago, inbox: inbox)

    expect(estimate(period: '7', inbox_id: inbox.id)).to include('count' => 1, 'available' => 1, 'total_cents' => 0.5, 'cap_cents' => 0.65,
                                                                 'enabled' => true, 'running' => false)
    expect(response).to have_http_status(:ok)
    expect(estimate['count']).to eq(2)
    expect(estimate(period: '90')['count']).to eq(3)
    expect(estimate(period: '90', max: 2)).to include('count' => 2, 'available' => 3, 'total_cents' => 1.0)
    expect(estimate(period: 'custom', from: 65.days.ago.to_date.iso8601, to: 50.days.ago.to_date.iso8601)['count']).to eq(1)
    expect(CrmAiBackgroundRun.count).to eq(0)
  end

  it 'uses the one limit saved on the card unless the screen sends another or none' do
    3.times { learning_conversation(account, at: 1.day.ago, inbox: inbox) }
    setting.update!(self_learning_daily_limit: 2)

    expect(estimate).to include('count' => 2, 'available' => 3)
    expect(estimate(max: 1)).to include('count' => 1, 'available' => 3)
    expect(estimate(max: '')).to include('count' => 3, 'available' => 3)
    expect(start(max: '')['queued']).to eq(3)
  end

  it 'reads every period and some inboxes' do
    other = create(:inbox, account: account)
    learning_conversation(account, at: 400.days.ago, inbox: inbox)
    learning_conversation(account, at: 1.day.ago, inbox: other)
    learning_conversation(account, at: 1.day.ago)

    expect(estimate(period: 'all')['count']).to eq(3)
    expect(estimate(period: 'all', inbox_ids: [inbox.id, other.id])['count']).to eq(2)
    expect(estimate(period: 'all', inbox_ids: [inbox.id, 0])).to eq('error' => 'inbox_not_found')
    start(period: 'all', inbox_ids: [inbox.id, other.id])
    expect(CrmAiBackgroundRun.last.details).to include('inbox_ids' => [inbox.id, other.id], 'requested' => 2)
    expect(CrmAiBackgroundRun.last.details.keys & %w[since only]).to be_empty
  end

  it 'refuses a part that is off or unknown' do
    learning_conversation(account, at: 1.day.ago, inbox: inbox)

    expect(estimate(only: 'pending')).to eq('error' => 'invalid_part')
    expect(estimate(only: 'evaluate')).to include('audit_enabled' => false, 'enabled' => true)
    expect(start(only: 'evaluate')['error']).to eq('audit_off')
    setting.update!(self_learning_enabled: false)
    expect(start(only: 'learn')['error']).to eq('off')
  end

  it 'starts only the part asked for, each one with its own switch and cost' do
    conversation = learning_conversation(account, at: 1.day.ago, inbox: inbox)
    CrmAiAuditSetting.for!(account).update!(enabled: true)
    conversation.messages.update_all(created_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    setting.update!(self_learning_enabled: false)

    expect(estimate).to include('audits' => true, 'total_cents' => 0.5) # one call for both
    expect(estimate(only: 'learn')).to include('audits' => false, 'total_cents' => 0.5)
    expect(estimate(only: 'evaluate')).to include('count' => 1, 'audit_enabled' => true, 'enabled' => false, 'total_cents' => 0.5)
    expect(start(only: 'evaluate')).to include('queued' => 1)
    expect(CrmAiBackgroundRun.last.details).to include('only' => 'evaluate')
  end

  it 'says how many get no rating because the customer never wrote' do
    CrmAiAuditSetting.for!(account).update!(enabled: true)
    conversations = Array.new(3) { learning_conversation(account, at: 1.day.ago, inbox: inbox) }
    Message.where(account: account).update_all(created_at: 1.day.ago) # rubocop:disable Rails/SkipsModelValidations
    conversations.first.messages.incoming.delete_all

    expect(estimate).to include('count' => 3, 'no_customer' => 1)
    expect(estimate(only: 'learn')).to include('count' => 3, 'no_customer' => 0)
    expect(estimate(only: 'evaluate')).to include('count' => 2, 'available' => 2, 'no_customer' => 1)
  end

  it 'refuses a period, a maximum or an inbox that is not valid' do
    expect(estimate(period: '15')).to eq('error' => 'invalid_period')
    expect(response).to have_http_status(:unprocessable_content)
    expect(estimate(period: 'custom', from: '2026-12-10')).to eq('error' => 'invalid_period')
    expect(estimate(max: '0')).to eq('error' => 'invalid_max')
    expect(estimate(max: '1.5')).to eq('error' => 'invalid_max')
    expect(estimate(inbox_id: 0)).to eq('error' => 'inbox_not_found')
    expect(estimate(inbox_id: create(:inbox).id)).to eq('error' => 'inbox_not_found')
  end

  it 'starts a reading and logs who asked, once at a time' do
    learning_conversation(account, at: 1.day.ago, inbox: inbox)

    expect { start }.to have_enqueued_job(Crm::Ai::DailyReadingJob)

    expect(response).to have_http_status(:ok)
    run = CrmAiBackgroundRun.last
    expect(response.parsed_body).to include('queued' => 1, 'run_id' => run.id)
    expect(run.details).to include('on_demand' => 1, 'requested' => 1, 'cap_cents' => 0.65)
    expect(CrmAiTeamActivity.last).to have_attributes(agent_kind: 'curator', user_id: admin.id)

    expect(start).to include('error' => 'running', 'running' => true)
    expect(response).to have_http_status(:conflict)
  end

  it 'never starts without a confirmation, whatever the cost' do
    learning_conversation(account, at: 1.day.ago, inbox: inbox)

    expect(start(confirmed: nil)).to include('error' => 'confirmation_required', 'count' => 1, 'total_cents' => 0.5)
    expect(response).to have_http_status(:unprocessable_content)
    expect(CrmAiBackgroundRun.count).to eq(0)
  end

  it 'asks again when the cost went up after the person saw it' do
    3.times { learning_conversation(account, at: 1.day.ago, inbox: inbox) }

    expect(start(confirmed_cents: 1.0)).to include('error' => 'confirmation_required', 'total_cents' => 1.5)
    expect(start(confirmed_cents: 1.5)['queued']).to eq(3)
  end

  it 'refuses to start when off, with nothing new or the AI blocked' do
    post path, params: { period: '7' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('nothing_new')

    learning_conversation(account, at: 1.day.ago, inbox: inbox)
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(:over_budget)
    post path, params: { period: '7' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to include('error' => 'over_budget', 'blocked_reason' => 'over_budget')

    setting.update!(self_learning_enabled: false)
    post path, params: { period: '7' }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('off')
    expect(CrmAiBackgroundRun.count).to eq(0)
  end

  it 'is for administrators only' do
    get path, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    post path, params: { period: '7' }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end
end
