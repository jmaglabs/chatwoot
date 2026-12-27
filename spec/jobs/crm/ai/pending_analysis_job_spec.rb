require 'rails_helper'

# Every AI call is a stub: no provider is called.
RSpec.describe Crm::Ai::PendingAnalysisJob do
  include ActiveJob::TestHelper

  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:choice) { Crm::Ai::AccountProvider.new(account, provider: 'openai', model: 'gpt-6-luna') }
  let(:conversations) { Array.new(3) { create(:conversation, account: account) } }
  let(:answer) do
    Crm::Ai::Result.success(content: '{"situation":"needs_reply","reason":"Pergunta sem resposta.","next_step":"Responder."}', usage: nil)
  end

  before do
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
    conversations.each do |conversation|
      create(:message, conversation: conversation, account: account, inbox: conversation.inbox, content: 'Oi?')
    end
  end

  def start
    Crm::Ai::PendingAnalysisRun.start!(account, conversations.map(&:id), choice: choice, user: admin)
  end

  def work_off(times = 5)
    times.times do
      jobs = enqueued_jobs.select { |job| job['job_class'] == described_class.name }
      break if jobs.empty?

      clear_enqueued_jobs
      jobs.each { |job| described_class.perform_now(*ActiveJob::Arguments.deserialize(job['arguments'])) }
    end
  end

  it 'analyses the queued conversations in batches and ends the run' do
    stub_const("#{described_class}::BATCH", 2)
    allow(client).to receive(:chat).and_return(answer)
    run = start
    expect(CrmAiConversationAnalysis.where(queued_run_id: run.id).count).to eq(3)

    work_off
    expect(CrmAiConversationAnalysis.pending.count).to eq(3)
    expect(CrmAiConversationAnalysis.where.not(queued_run_id: nil)).to be_empty
    expect(run.reload).to have_attributes(status: 'ok', items_processed: 3, kind: 'pending_analysis')
    expect(run.details).to include('total' => 3, 'analysed' => 3)
  end

  it 'stops when the AI is blocked and leaves the rest as it was' do
    allow(client).to receive(:chat).and_return(answer, Crm::Ai::Result.blocked(:over_budget, usage: nil))
    run = start
    work_off

    expect(run.reload).to have_attributes(status: 'skipped', skip_reason: 'over_budget', items_processed: 1)
    expect(CrmAiConversationAnalysis.analyzed.count).to eq(1)
    expect(CrmAiConversationAnalysis.where.not(queued_run_id: nil)).to be_empty
  end

  it 'stops at the first call the provider refuses' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('unauthorized', usage: nil, refused: true))
    run = start
    work_off

    expect(client).to have_received(:chat).once
    expect(run.reload).to have_attributes(status: 'skipped', skip_reason: 'unauthorized', items_processed: 0)
    expect(CrmAiConversationAnalysis.where.not(queued_run_id: nil)).to be_empty
  end

  it 'reads a conversation again later when the provider asks to slow down' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.failure('rate_limited', usage: nil), answer)
    run = start
    work_off(1)
    expect(enqueued_jobs.last['scheduled_at']).to be_present
    expect(CrmAiConversationAnalysis.where(queued_run_id: run.id).count).to eq(3)

    work_off
    expect(run.reload).to have_attributes(status: 'ok', items_processed: 3)
    expect(run.details['slow_downs']).to eq(1)
  end

  it 'does nothing more after a cancel' do
    allow(client).to receive(:chat).and_return(answer)
    run = start
    Crm::Ai::PendingAnalysisRun.cancel!(run)
    work_off

    expect(client).not_to have_received(:chat)
    expect(run.reload.details['cancelled']).to eq(1)
    expect(run.status).not_to eq('running')
    expect(CrmAiConversationAnalysis.where.not(queued_run_id: nil)).to be_empty
  end

  it 'starts only one run at a time per account' do
    run = start

    expect(start).to be_nil
    expect(CrmAiBackgroundRun.where(account: account, kind: 'pending_analysis').pluck(:id)).to eq([run.id])
  end

  it 'ends the run as an error on an unexpected error, so a new one can start' do
    allow(client).to receive(:chat).and_raise(ArgumentError, 'boom')
    run = start

    expect { work_off(1) }.to raise_error(ArgumentError)
    expect(run.reload).to have_attributes(status: 'error', error_code: 'internal')
    expect(CrmAiConversationAnalysis.where.not(queued_run_id: nil)).to be_empty
    expect(Crm::Ai::PendingAnalysisRun.current(account)).to be_nil
  end

  # With the providers faked over HTTP (no paid call).
  describe 'the main AI and the reserves of the account' do
    include_context 'with CRM AI account key encryption'

    let(:openai) { create(:crm_ai_provider_key, account: account, api_key: 'fixture-openai-main') }
    let(:gemini) { create(:crm_ai_provider_key, account: account, provider: 'gemini', api_key: 'fixture-gemini-reserve') }
    let(:choice) { Crm::Ai::PendingAnalysisTargets.choice(account, provider: nil, model: nil) }
    let(:no_credit) { { error: { message: 'You exceeded your quota', code: 'insufficient_quota' } } }
    let!(:setting) do
      create(:crm_ai_setting, :active, account: account,
                                       ai_chain: [{ provider: 'openai', key_id: openai.id, model: 'gpt-6-luna' },
                                                  { provider: 'gemini', key_id: gemini.id, model: 'gemini-3.5-flash-lite' }])
    end

    before do
      allow(Crm::Ai::Client).to receive(:new).and_call_original
      fake(/api\.openai\.com/, 429, no_credit)
    end

    around do |example|
      WebMock.disable_net_connect!
      example.run
    ensure
      WebMock.disable_net_connect!(allow_localhost: true)
    end

    def fake(url, status, body)
      stub_request(:post, url).to_return(status: status, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
    end

    def cost_by_model(run)
      run.usages.group(:model).sum(:cost_cents)
    end

    it 'goes on with the reserve when the main AI has no credit, and saves the model and the cost of who answered' do
      fake(/generativelanguage\.googleapis\.com/, 200,
           { candidates: [{ content: { role: 'model', parts: [{ text: answer.content }] }, finishReason: 'STOP' }],
             usageMetadata: { promptTokenCount: 1_000, candidatesTokenCount: 200 } })
      run = start
      work_off

      expect(run.reload).to have_attributes(status: 'ok', items_processed: 3)
      expect(CrmAiConversationAnalysis.pluck(:situation, :model, :error_code)).to eq([['needs_reply', 'gemini-3.5-flash-lite', nil]] * 3)
      # The key without credit rests: only the first conversation tries it.
      expect(run.usages.order(:id).pluck(:model, :status, :error_code)).to eq(
        [%w[gpt-6-luna error payment_required], *([['gemini-3.5-flash-lite', 'ok', nil]] * 3)]
      )
      expect(cost_by_model(run)).to match('gpt-6-luna' => 0, 'gemini-3.5-flash-lite' => be_positive)
    end

    it 'stops when nobody answers and leaves the rest as it was' do
      fake(/generativelanguage\.googleapis\.com/, 401, { error: { message: 'bad key' } })
      run = start
      work_off

      expect(run.usages.order(:id).pluck(:provider, :error_code)).to eq([%w[openai payment_required], %w[gemini unauthorized]])
      expect(run.reload).to have_attributes(status: 'skipped', items_processed: 0)
      expect(run.skip_reason).to be_in(%w[payment_required unauthorized])
      expect(CrmAiConversationAnalysis.where.not(queued_run_id: nil)).to be_empty
      expect(CrmAiConversationAnalysis.analyzed).to be_empty
    end

    it 'calls nobody when AI is turned off after it was queued' do
      asked = stub_request(:any, /./)
      run = start
      setting.update!(enabled: false)
      work_off

      expect(asked).not_to have_been_requested
      expect(run.reload).to have_attributes(status: 'skipped', skip_reason: 'disabled')
    end
  end
end
