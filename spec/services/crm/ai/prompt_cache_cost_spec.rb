require 'rails_helper'

# The cost of a call whose input goes through the prompt cache of the provider, with the
# provider faked over HTTP (no paid call).
RSpec.describe 'CRM AI cost with the prompt cache of the provider' do # rubocop:disable RSpec/DescribeClass
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:provider) { 'openai' }
  let(:model) { 'gpt-6.1-sol' }
  let(:text) { 'Tudo certo.' }
  let(:openai_url) { 'https://api.openai.com/v1/responses' }
  let(:setting) { CrmAiSetting.for(account) }

  before do
    create(:crm_ai_setting, :active, account: account)
    choose_main_ai(account, provider, model)
  end

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def answer_with(url, body)
    stub_request(:post, url).to_return(status: 200, body: body.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def openai_answer(input, output: 150, **details)
    answer_with(openai_url, id: 'r', object: 'response', status: 'completed', model: model,
                            output: [{ type: 'message', id: 'm', role: 'assistant', status: 'completed',
                                       content: [{ type: 'output_text', text: text, annotations: [] }] }],
                            usage: { input_tokens: input, output_tokens: output, input_tokens_details: details }.compact_blank)
  end

  def ask(max_tokens: 100)
    Crm::Ai::Client.new(account: account, feature: 'self_learning').chat(prompt: 'Oi', max_tokens: max_tokens)
  end

  it 'charges what OpenAI read from and wrote to the cache, and records all of the input' do
    openai_answer(6_003, cached_tokens: 2_000, cache_write_tokens: 4_000)

    # 3 x US$ 2 + 2,000 x US$ 0.10 + 4,000 x US$ 2.50 + 150 x US$ 10, per 1M tokens.
    expect(ask.usage).to have_attributes(status: 'ok', model: model, input_tokens: 6_003, output_tokens: 150, cost_cents: BigDecimal('1.1706'))
  end

  it 'charges the plain price when nothing went through the cache' do
    openai_answer(6_003)

    expect(ask.usage).to have_attributes(input_tokens: 6_003, cost_cents: BigDecimal('1.3506'))
  end

  it 'counts it in the monthly limit: the next call that does not fit is not made' do
    setting.update!(monthly_budget_cents: 6)
    openai_answer(6_003, cached_tokens: 0, cache_write_tokens: 6_000)

    # Each one costs 1.6506 and holds at least 4.1 before it is made.
    results = Array.new(3) { ask }

    expect(results.map { |result| result.usage.status }).to eq(%w[ok ok blocked_budget])
    expect(WebMock).to have_requested(:post, openai_url).twice
  end

  it 'holds from the limit the price of writing all of the input to the cache' do
    call = { history: [], prompt: 'a' * 30_000, system: nil, tools: [], max_tokens: 100 }

    # 10,000 x US$ 2.50 + 4,100 (with the room to reason) x US$ 10, per 1M tokens.
    expect(Crm::Ai::Client.new(account: account, feature: 'self_learning').send(:estimate_cents, call)).to eq(BigDecimal('6.6'))
  end

  context 'with an OpenAI model of Chat Completions' do
    let(:model) { 'gpt-4o-mini' }

    it 'charges the cached part at its price' do
      answer_with('https://api.openai.com/v1/chat/completions',
                  id: 'c', object: 'chat.completion', model: model,
                  choices: [{ index: 0, finish_reason: 'stop', message: { role: 'assistant', content: text } }],
                  usage: { prompt_tokens: 3_000, completion_tokens: 100, total_tokens: 3_100, prompt_tokens_details: { cached_tokens: 2_000 } })

      expect(ask.usage).to have_attributes(input_tokens: 3_000, cost_cents: BigDecimal('0.036'))
    end
  end

  context 'with Anthropic' do
    let(:provider) { 'anthropic' }
    let(:model) { 'claude-sonnet-5-5' }

    def claude_answer(**usage)
      answer_with(%r{api\.anthropic\.com/v1/messages}, id: 'm', type: 'message', role: 'assistant', model: model, stop_reason: 'end_turn',
                                                       content: [{ type: 'text', text: text }], usage: { output_tokens: 300, **usage })
    end

    it 'costs the same as before without a cache' do
      claude_answer(input_tokens: 7_500)

      expect(ask.usage).to have_attributes(input_tokens: 7_500, cost_cents: BigDecimal('1.8'))
    end

    it 'adds what the cache read and wrote' do
      claude_answer(input_tokens: 500, cache_read_input_tokens: 4_000, cache_creation_input_tokens: 3_000)

      expect(ask.usage).to have_attributes(input_tokens: 7_500, cost_cents: BigDecimal('1.19'))
    end
  end

  context 'with Gemini' do
    let(:provider) { 'gemini' }
    let(:model) { 'gemini-3.8-flash' }

    it 'charges the cached part at its price' do
      answer_with(/generativelanguage\.googleapis\.com/,
                  candidates: [{ content: { role: 'model', parts: [{ text: text }] }, finishReason: 'STOP' }],
                  usageMetadata: { promptTokenCount: 6_000, cachedContentTokenCount: 4_000, candidatesTokenCount: 100 })

      # Google doubles its price in 2027 (Crm::Ai::Pricing::ANNOUNCED).
      costs = [Time.utc(2026, 12, 31), Time.utc(2027, 1, 2)].map { |now| travel_to(now) { ask.usage } }
      expect(costs.map(&:input_tokens)).to eq([6_000, 6_000])
      expect(costs.map(&:cost_cents)).to eq([BigDecimal('0.2175'), BigDecimal('0.435')])
    end
  end

  describe 'a reading of a period' do
    include ActiveJob::TestHelper

    let(:inbox) { create(:inbox, account: account) }
    let(:text) { { items: [], company: [] }.to_json }

    before do
      setting.update!(self_learning_enabled: true)
      5.times { |index| learning_conversation(account, at: (index + 1).hours.ago, inbox: inbox) }
      openai_answer(6_003, cached_tokens: 0, cache_write_tokens: 6_000) # 1.6506 each
    end

    it 'stops at its ceiling, with what the cache cost' do
      run = Crm::Ai::SelfLearningRequest.start!(account, Crm::Ai::SelfLearningTargets.new(account, range: 30.days.ago..Time.current),
                                                user: create(:user, account: account, role: :administrator))
      run.update!(details: run.details.merge('cap_cents' => 4))
      5.times { Crm::Ai::DailyReadingJob.perform_now(run.id, run.details['chain']) if run.reload.status == 'running' }

      # The third one reaches the ceiling of 4 cents and nothing else is read.
      expect(run.reload).to have_attributes(status: 'ok', items_processed: 3, stopped_code: 'cost_cap', cost_cents: BigDecimal('4.9518'),
                                            input_tokens: 18_009)
    end
  end
end
