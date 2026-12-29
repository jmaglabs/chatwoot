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
    conversation.update_columns(status: :resolved) # rubocop:disable Rails/SkipsModelValidations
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
    account.conversations.update_all(status: :resolved) # rubocop:disable Rails/SkipsModelValidations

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

  describe 'finding what is left to do in the same reading' do
    include_context 'with CRM AI account key encryption'

    before do
      choose_main_ai(account)
      learning_conversation(account, at: 1.day.ago, inbox: inbox).resolved!
      learning_conversation(account, at: 2.days.ago, inbox: inbox)
    end

    let(:asked) { { only: 'learn', pending: true, statuses: ['resolved'], again: false } }

    it 'has one count, one cost and one limit' do
      expect(estimate(only: 'learn')).to include('count' => 2, 'pending' => nil)
      expect(estimate(**asked)).to include('count' => 2, 'available' => 2, 'total_cents' => 1.5, 'cap_cents' => 1.95,
                                           'pending' => include('count' => 1, 'apart' => 0, 'running' => false), 'running' => false)
      expect(response.parsed_body['pending']['options']).to eq([{ 'provider' => 'openai', 'model' => 'gpt-6-luna', 'default' => true }])
      expect(estimate(**asked, max: 1)).to include('count' => 1, 'available' => 2)
    end

    it 'counts what is only to find, with the statuses and again of the person' do
      learning_conversation(account, at: 3.days.ago, inbox: inbox, human_reply: false).snoozed!

      expect(estimate(**asked)['count']).to eq(2)
      expect(estimate(**asked, statuses: %w[resolved snoozed])).to include('count' => 3, 'pending' => include('count' => 2, 'apart' => 1))
    end

    it 'starts it all after one yes, and only one at a time' do
      expect { start(**asked, confirmed_cents: 1.5) }.to have_enqueued_job(Crm::Ai::DailyReadingJob).once

      run = CrmAiBackgroundRun.sole
      expect(response.parsed_body).to include('queued' => 2, 'run_id' => run.id)
      expect(run.details['pending']).to eq('provider' => 'openai', 'model' => 'gpt-6-luna', 'total' => 1, 'together' => 1)
      expect(start(**asked)['error']).to eq('running')
      expect(response).to have_http_status(:conflict)

      post "/api/v1/accounts/#{account.id}/crm/conversation_analyses/analyze_many", params: { period: '7' },
                                                                                    headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:conflict)
      expect(CrmAiBackgroundRun.count).to eq(1)
    end

    it 'waits for an analysis going on, that does not hold a reading without this part' do
      choice = Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna')
      Crm::Ai::PendingAnalysisRun.start!(account, [account.conversations.first.id], choice: choice, user: admin)

      expect(estimate(**asked)).to include('running' => false, 'pending' => include('running' => true))
      expect(start(**asked)['error']).to eq('running')
      expect(start(only: 'learn')['queued']).to eq(2)
    end

    it 'refuses a model the account cannot use' do
      expect(start(**asked, provider: 'anthropic', model: 'claude-haiku-4-5')['error']).to eq('no_model')
      expect(CrmAiBackgroundRun.count).to eq(0)
    end

    it 'cancels the reading, for administrators only' do
      start(**asked)
      delete path, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
      expect(CrmAiBackgroundRun.sole).not_to be_cancelled

      delete path, headers: admin.create_new_auth_token
      expect(response.parsed_body['last_run']).to include('status' => 'running', 'cancelling' => true,
                                                          'pending' => { 'total' => 1, 'analysed' => 0, 'failed' => 0 })
    end

    it 'does not cancel the daily reading' do
      Crm::Ai::DailyReadingJob.start!(account, 'self_learning')
      delete path, headers: admin.create_new_auth_token
      expect(CrmAiBackgroundRun.sole).not_to be_cancelled
    end
  end

  it 'is for administrators only' do
    get path, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)

    post path, params: { period: '7' }, headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end
end
