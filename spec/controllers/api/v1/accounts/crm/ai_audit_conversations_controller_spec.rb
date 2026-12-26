require 'rails_helper'

# No AI call is made here: the audit only gets queued.
RSpec.describe 'CRM AI audit conversations API', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/ai_audit_conversations" }
  let(:period) { { since: '2026-12-10', until: '2026-12-20' } }

  before do
    CrmAiAuditSetting.for!(account)
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(nil)
  end

  def answered(at, customer: true)
    conversation = create(:conversation, account: account)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, created_at: at) if customer
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                     sender: admin, content: 'Olá!', created_at: at)
    conversation
  end

  it 'lists the conversations of the period, administrators only' do
    conversation = answered(zone.local(2026, 12, 19, 10))

    get path, params: period, headers: admin.create_new_auth_token
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['payload'].pick('id', 'state')).to eq([conversation.id, 'none'])
    expect(response.parsed_body['meta']['counts']).to include('none' => 1, 'all' => 1)

    get path, params: period, headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
    post "#{path}/audit", params: period.merge(all: true), headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it 'refuses a period without a start, upside down or longer than a year' do
    [{}, { since: '2026-12-20', until: '2026-12-10' }, { since: '2025-12-01', until: '2026-12-20' }, { since: '20/12/2026' }].each do |params|
      get path, params: params, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('invalid_period')
    end
  end

  it 'estimates the cost before the audit, for the whole period or the chosen ones' do
    answered(zone.local(2026, 12, 19, 10))
    second = answered(zone.local(2026, 12, 18, 10))

    get "#{path}/estimate", params: period.merge(all: true), headers: admin.create_new_auth_token
    body = response.parsed_body
    expect(body).to include('count' => 2, 'pending' => 2, 'limit' => 200, 'running' => false, 'criteria' => 5, 'blocked_reason' => nil)
    expect(body['total_cents']).to be_within(0.0001).of(body['per_review_cents'] * 2)

    get "#{path}/estimate", params: period.merge(ids: [second.id]), headers: admin.create_new_auth_token
    expect(response.parsed_body).to include('count' => 1, 'pending' => 1, 'no_customer' => 0)

    answered(zone.local(2026, 12, 18, 11), customer: false)
    get "#{path}/estimate", params: period.merge(all: true), headers: admin.create_new_auth_token
    expect(response.parsed_body).to include('count' => 3, 'no_customer' => 1, 'total_cents' => body['total_cents'])
  end

  it 'queues the audit as one background run, one at a time' do
    first = answered(zone.local(2026, 12, 19, 10))
    second = answered(zone.local(2026, 12, 18, 10))

    expect do
      post "#{path}/audit", params: period.merge(all: true), headers: admin.create_new_auth_token, as: :json
    end.to have_enqueued_job(Crm::Ai::AuditConversationsJob)
    run = CrmAiBackgroundRun.sole
    expect(response.parsed_body).to eq('queued' => 2, 'run_id' => run.id)
    expect(run).to have_attributes(kind: 'audit_on_demand', status: 'running')
    expect(Crm::Ai::AuditConversationsJob).to have_been_enqueued.with(account.id, run.id, [[first.id, '2026-12-19'], [second.id, '2026-12-18']])

    post "#{path}/audit", params: period.merge(all: true), headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:conflict)
  end

  it 'does not queue an audit with nothing to rate or with the AI blocked' do
    post "#{path}/audit", params: period.merge(all: true), headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to eq('error' => 'nothing_to_audit')

    answered(zone.local(2026, 12, 19, 10))
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_return(:disabled)
    post "#{path}/audit", params: period.merge(all: true), headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body).to eq('error' => 'disabled')
    expect(CrmAiBackgroundRun.count).to eq(0)
  end

  it 'marks conversations to be rated again and takes the mark off' do
    conversation = answered(zone.local(2026, 12, 19, 10))
    review = create(:crm_ai_audit_review, account: account, subject: conversation, conversation: conversation,
                                          report_date: Date.new(2026, 12, 19))

    post "#{path}/mark", params: period.merge(ids: [conversation.id]), headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body).to eq('marked' => 1)
    expect(review.reload.reaudit_requested_at).to be_present

    get path, params: period.merge(state: 'marked'), headers: admin.create_new_auth_token
    expect(response.parsed_body['payload'].pick('state')).to eq('marked')

    post "#{path}/mark", params: period.merge(ids: [conversation.id], marked: false), headers: admin.create_new_auth_token, as: :json
    expect(review.reload.reaudit_requested_at).to be_nil
  end
end
