require 'rails_helper'

# Every AI call is a stub: no provider is called.
RSpec.describe 'CRM conversation analyses API', type: :request do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:other_inbox) { create(:inbox, account: account) }
  let(:path) { "/api/v1/accounts/#{account.id}/crm/conversation_analyses" }
  let(:client) { instance_double(Crm::Ai::Client) }

  include_context 'with CRM AI account key encryption'

  before do
    create(:crm_ai_setting, :active, :with_api_key, account: account)
    create(:inbox_member, inbox: inbox, user: agent)
    allow(Crm::Ai::Client).to receive_messages(new: client, account_blocked_reason: nil)
    allow(client).to receive(:chat)
      .and_return(Crm::Ai::Result.success(content: '{"situation":"needs_reply","reason":"Sem resposta.","next_step":"Responder."}',
                                          usage: nil))
  end

  def conversation_in(target_inbox, status: :resolved, text: 'Oi, tudo bem?', at: 1.hour.ago)
    conversation = create(:conversation, account: account, inbox: target_inbox)
    create(:message, conversation: conversation, account: account, inbox: target_inbox, content: text, created_at: at)
    # A customer message reopens a resolved conversation: the status comes after it.
    conversation.update_columns(last_activity_at: at, last_message_at: at, status: Conversation.statuses[status]) # rubocop:disable Rails/SkipsModelValidations
    conversation
  end

  it 'analyses one conversation for an administrator and shows it to whoever sees the conversation' do
    conversation = conversation_in(inbox)

    post "#{path}/#{conversation.display_id}/analyze", headers: agent.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unauthorized)

    post "#{path}/#{conversation.display_id}/analyze", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['analysis']).to include('situation' => 'needs_reply', 'next_step' => 'Responder.', 'changed_since' => false)

    get "#{path}/#{conversation.display_id}", headers: agent.create_new_auth_token
    expect(response.parsed_body).to include('can_analyze' => false)
    expect(response.parsed_body['analysis']['reason']).to eq('Sem resposta.')

    hidden = conversation_in(other_inbox)
    get "#{path}/#{hidden.display_id}", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:not_found)
  end

  it 'pays for one reading when the same conversation is asked for again meanwhile' do
    conversation = conversation_in(inbox)
    other = conversation_in(inbox)
    analyze = lambda do |target|
      post "#{path}/#{target.display_id}/analyze", headers: admin.create_new_auth_token, as: :json
      [response.status, response.parsed_body['error']]
    end
    key = format(Redis::Alfred::CRM_CONVERSATION_ANALYSIS_MUTEX, conversation_id: conversation.id)
    Redis::LockManager.new.lock(key, 1.minute)

    expect(analyze.call(conversation)).to eq([409, 'already_reading'])
    expect(client).not_to have_received(:chat)
    expect(analyze.call(other)).to eq([200, nil])

    Redis::LockManager.new.unlock(key)
    expect(analyze.call(conversation)).to eq([200, nil])
    # Free again once it was read.
    expect(analyze.call(conversation)).to eq([200, nil])
    expect(client).to have_received(:chat).exactly(3).times
  end

  it 'calls no AI without a main AI in Geral, even with a saved key and an agent with its own' do
    conversation = conversation_in(inbox)
    create(:crm_ai_agent, account: account, provider: 'openai', model: 'gpt-6-luna')
    CrmAiSetting.find_by!(account_id: account.id).update!(ai_chain: [])
    allow(Crm::Ai::Client).to receive(:account_blocked_reason).and_call_original
    allow(Crm::Ai::Client).to receive(:new).and_call_original
    asked = stub_request(:any, /./)

    post "#{path}/#{conversation.display_id}/analyze", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)
    expect(response.parsed_body['error']).to eq('provider_missing')

    get "#{path}/estimate", headers: admin.create_new_auth_token
    expect(response.parsed_body).to include('options' => [], 'blocked_reason' => 'provider_missing')
    post "#{path}/analyze_many", params: { period: 'all' }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:unprocessable_entity)

    expect(asked).not_to have_been_requested
    expect([CrmAiUsage.count, CrmAiConversationAnalysis.count, CrmAiBackgroundRun.count]).to eq([0, 0, 0])
  end

  it 'estimates how many and the cost per AI choice, by inbox, period and status' do
    conversation_in(inbox)
    # The attendance goes on: nothing to look for yet.
    conversation_in(inbox, status: :open)
    conversation_in(inbox, status: :pending)
    conversation_in(other_inbox, status: :snoozed, text: 'x' * 900)
    conversation_in(inbox, at: 40.days.ago)

    get "#{path}/estimate", params: { inbox_ids: [inbox.id], since: 7.days.ago.to_date.iso8601 }, headers: admin.create_new_auth_token
    body = response.parsed_body
    expect(body).to include('count' => 1, 'queued' => 1, 'limit' => 3000, 'running' => false, 'blocked_reason' => nil)
    option = body['options'].first
    expect(option).to include('provider' => 'openai', 'model' => 'gpt-6-luna', 'default' => true)
    expect(option['total_cents']).to be > 0

    get "#{path}/estimate", headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(3)
    expect(response.parsed_body['options'].first['total_cents']).to be > option['total_cents']

    get "#{path}/estimate", params: { since: 'ontem' }, headers: admin.create_new_auth_token
    expect(response.parsed_body['error']).to eq('invalid_period')
    get "#{path}/estimate", headers: agent.create_new_auth_token
    expect(response).to have_http_status(:unauthorized)
  end

  it 'takes the periods of Analisar período and reads at most the number asked, the newest first' do
    estimate = lambda do |**params|
      get "#{path}/estimate", params: params, headers: admin.create_new_auth_token
      response.parsed_body
    end
    conversation_in(inbox, at: 200.days.ago)
    recent = conversation_in(inbox)

    expect(estimate.call(period: '7')['count']).to eq(1)
    expect(estimate.call(period: 'all', max: 1)).to include('count' => 2, 'queued' => 1, 'limit' => 1)
    expect(estimate.call(period: 'all', max: '')).to include('queued' => 2, 'limit' => 3000)
    expect(estimate.call(period: 'custom', from: 210.days.ago.to_date.iso8601, to: 190.days.ago.to_date.iso8601)['count']).to eq(1)
    expect(estimate.call(period: '15')).to eq('error' => 'invalid_period')

    post "#{path}/analyze_many", params: { period: 'all', max: 1 }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['queued']).to eq(1)
    expect(CrmAiConversationAnalysis.where.not(queued_run_id: nil).pluck(:conversation_id)).to eq([recent.id])
  end

  it 'never counts or analyses a WhatsApp group' do
    conversation_in(inbox)
    group = conversation_in(inbox)
    group.update_columns(group_chat: true) # rubocop:disable Rails/SkipsModelValidations

    get "#{path}/estimate", headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(1)

    get "#{path}/estimate", params: { ids: [group.display_id] }, headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(0)
  end

  it 'never counts, analyses or shows an email conversation, not even a chosen one' do
    chat = conversation_in(inbox)
    email_inbox = create(:channel_email, account: account).inbox
    mail = conversation_in(email_inbox)

    get "#{path}/estimate", headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(1)

    get "#{path}/estimate", params: { inbox_ids: [email_inbox.id] }, headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(0)

    get "#{path}/estimate", params: { ids: [mail.display_id, chat.display_id] }, headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(1)

    post "#{path}/#{mail.display_id}/analyze", headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:not_found)
  end

  it 'leaves out the ones already analysed unless asked to analyse again' do
    done = conversation_in(inbox)
    conversation_in(inbox)
    post "#{path}/#{done.display_id}/analyze", headers: admin.create_new_auth_token, as: :json

    get "#{path}/estimate", headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(1)
    get "#{path}/estimate", params: { again: true }, headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(2)

    create(:message, conversation: done, account: account, inbox: inbox, content: 'Alguém?')
    done.update_columns(status: Conversation.statuses[:resolved]) # rubocop:disable Rails/SkipsModelValidations
    get "#{path}/estimate", headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(2)
  end

  it 'queues the chosen ones, one run at a time' do
    first = conversation_in(inbox)
    second = conversation_in(other_inbox)

    post "#{path}/analyze_many", params: { ids: [first.display_id, second.display_id] }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:ok)
    expect(response.parsed_body['queued']).to eq(2)
    expect(response.parsed_body['run']).to include('status' => 'running', 'total' => 2, 'processed' => 0)
    expect(enqueued_jobs.pluck('job_class')).to include('Crm::Ai::PendingAnalysisJob')

    post "#{path}/analyze_many", params: { ids: [first.display_id] }, headers: admin.create_new_auth_token, as: :json
    expect(response).to have_http_status(:conflict)

    get "#{path}/#{first.display_id}", headers: admin.create_new_auth_token
    expect(response.parsed_body['queued']).to be(true)
  end

  it 'cancels the running run' do
    conversation = conversation_in(inbox)
    post "#{path}/analyze_many", params: { ids: [conversation.display_id] }, headers: admin.create_new_auth_token, as: :json

    post "#{path}/cancel", headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['run']).to include('cancelled' => true)
    expect(response.parsed_body['run']['status']).not_to eq('running')
    get "#{path}/progress", headers: admin.create_new_auth_token
    expect(response.parsed_body['run']['cancelled']).to be(true)
    expect(CrmAiConversationAnalysis.where.not(queued_run_id: nil)).to be_empty
  end

  it 'refuses a model the account cannot use and an empty selection' do
    conversation = conversation_in(inbox)
    post "#{path}/analyze_many", params: { ids: [conversation.display_id], provider: 'anthropic', model: 'claude-opus-4-7' },
                                 headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('no_model')

    post "#{path}/analyze_many", params: { ids: [999_999] }, headers: admin.create_new_auth_token, as: :json
    expect(response.parsed_body['error']).to eq('nothing_to_analyze')
  end

  it 'lists the AI choices and the inboxes' do
    inbox
    get "#{path}/choices", headers: admin.create_new_auth_token
    body = response.parsed_body
    expect(body['models'].first).to include('provider' => 'openai', 'model' => 'gpt-6-luna', 'default' => true)
    expect(body['inboxes'].pluck('id')).to include(inbox.id)
    expect(body['statuses']).to eq(%w[resolved snoozed])
    expect(body['run']).to be_nil
  end

  it 'reads nothing while the attendance goes on, not even a chosen one, and hides the reading made before' do
    conversation = conversation_in(inbox)
    post "#{path}/#{conversation.display_id}/analyze", headers: admin.create_new_auth_token, as: :json
    conversation.update_columns(status: Conversation.statuses[:open]) # rubocop:disable Rails/SkipsModelValidations

    get "#{path}/#{conversation.display_id}", headers: admin.create_new_auth_token
    expect(response.parsed_body).to include('analysis' => nil, 'can_analyze' => false, 'after_close' => true)
    get "#{path}/#{conversation.display_id}", headers: agent.create_new_auth_token
    expect(response.parsed_body).to include('analysis' => nil, 'can_analyze' => false, 'after_close' => false)

    post "#{path}/#{conversation.display_id}/analyze", headers: admin.create_new_auth_token, as: :json
    expect([response.status, response.parsed_body['error']]).to eq([422, 'still_open'])
    get "#{path}/estimate", params: { ids: [conversation.display_id] }, headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(0)
    get "#{path}/estimate", params: { statuses: %w[open pending] }, headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(0)
    expect(client).to have_received(:chat).once
  end

  it 'finds again the ones resolved after the reading' do
    conversation = conversation_in(inbox)
    post "#{path}/#{conversation.display_id}/analyze", headers: admin.create_new_auth_token, as: :json
    CrmAiConversationAnalysis.outdate!(conversation, 1.second.from_now)

    get "#{path}/#{conversation.display_id}", headers: admin.create_new_auth_token
    expect(response.parsed_body).to include('analysis' => nil, 'can_analyze' => true)
    get "#{path}/estimate", headers: admin.create_new_auth_token
    expect(response.parsed_body['count']).to eq(1)
  end

  describe 'POST settle' do
    let(:conversation) { conversation_in(inbox) }

    def settle(user, target = conversation, **params)
      post "#{path}/#{target.display_id}/settle", params: params, headers: user.create_new_auth_token, as: :json
    end

    it 'marks it as done for who may take the conversation, and takes it back' do
      post "#{path}/#{conversation.display_id}/analyze", headers: admin.create_new_auth_token, as: :json
      row = CrmAiConversationAnalysis.sole

      settle(agent)
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('can_settle' => true, 'analysis' => include('settled' => true, 'situation' => 'needs_reply'))
      expect(row.reload).to have_attributes(settled_by: agent, settled_at: be_present)

      settle(agent, settled: false)
      expect(response.parsed_body['analysis']).to include('settled' => false)
      expect(row.reload).to have_attributes(settled_by: nil, settled_at: nil)
      expect(conversation.reload).to be_resolved
    end

    it 'has nothing to mark without a reading or with the conversation open' do
      settle(admin)
      expect([response.status, response.parsed_body['error']]).to eq([422, 'no_analysis'])

      post "#{path}/#{conversation.display_id}/analyze", headers: admin.create_new_auth_token, as: :json
      conversation.update_columns(status: Conversation.statuses[:open]) # rubocop:disable Rails/SkipsModelValidations
      settle(admin)
      expect(response).to have_http_status(:unprocessable_entity)
      expect(CrmAiConversationAnalysis.sole.settled_at).to be_nil
    end

    it 'is not for who cannot see the conversation' do
      settle(agent, conversation_in(other_inbox))
      expect(response).to have_http_status(:not_found)
    end
  end
end
