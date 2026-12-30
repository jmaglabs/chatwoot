require 'rails_helper'

RSpec.describe Crm::Ai::Client do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let!(:setting) { create(:crm_ai_setting, :active, account: account, monthly_budget_cents: 10_000) }
  let(:llm) { instance_double(RubyLLM::Chat) }
  let(:llm_messages) { [] }
  let(:client) { described_class.new(account: account, feature: 'agent', source: setting, conversation: conversation) }

  include_context 'with CRM AI account key encryption'

  # No test here may reach a provider: every host is blocked (not even localhost).
  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  # The account's own key; there is no platform key.
  def register_provider_key(provider: 'openai', model: 'gpt-6-luna')
    choose_main_ai(account, provider, model)
    setting.reload
  end

  def stub_provider_chat
    allow(Crm::Ai::AccountProvider).to receive(:new).and_wrap_original do |original, *args, **options|
      original.call(*args, **options).tap { |provider| allow(provider).to receive(:chat).and_return(llm) }
    end
  end

  def stub_llm_builder(input, output)
    allow(llm).to receive_messages(messages: llm_messages, tokens: RubyLLM::Tokens.new(input: input, output: output))
    %i[with_instructions with_tools with_temperature with_max_output_tokens].each do |method|
      allow(llm).to receive(method).and_return(llm)
    end
    allow(llm).to receive(:add_message) { |attributes| llm_messages << RubyLLM::Message.new(attributes) }
  end

  def stub_llm_reply(content: 'Olá! Posso ajudar?', input: 1_200, output: 300, tool_message: nil)
    stub_llm_builder(input, output)
    reply = RubyLLM::Message.new(role: :assistant, content: content, input_tokens: input, output_tokens: output)
    allow(llm).to receive(:ask) do |prompt|
      llm_messages.push(RubyLLM::Message.new(role: :user, content: prompt), *tool_message, reply)
      reply
    end
    allow(llm).to receive(:complete) { llm_messages.push(reply).last }
  end

  shared_examples 'a blocked call' do |reason, status|
    it "records #{status} without calling the provider" do
      stub_provider_chat
      stub_llm_reply
      result = nil

      expect { result = client.chat(prompt: 'Olá') }.to change(CrmAiUsage, :count).by(1)

      expect(result).to have_attributes(ok?: false, blocked?: true, blocked_reason: reason, content: nil)
      expect(result.usage).to have_attributes(status: status, error_code: reason.to_s, feature: 'agent',
                                              input_tokens: 0, output_tokens: 0, cost_cents: 0, account_id: account.id)
      expect(llm).not_to have_received(:ask)
      expect(llm).not_to have_received(:complete)
    end
  end

  describe 'blocked calls' do
    context 'when AI is off for the account' do
      before do
        register_provider_key
        setting.update!(enabled: false)
      end

      it_behaves_like 'a blocked call', :disabled, 'blocked_disabled'
    end

    context 'when the account never saved settings' do
      let(:setting) { nil }

      # AI is on by default, but there is no key yet.
      it_behaves_like 'a blocked call', :provider_missing, 'blocked_provider'
    end

    context 'when the platform has a key but the account does not' do
      before { create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'fixture-platform-key') }

      it_behaves_like 'a blocked call', :provider_missing, 'blocked_provider'
    end

    context 'when the budget is used up' do
      before do
        register_provider_key
        create(:crm_ai_usage, account: account, cost_cents: 10_000)
      end

      it_behaves_like 'a blocked call', :over_budget, 'blocked_budget'
    end

    context 'when the call would go over the budget' do
      before do
        register_provider_key
        # 0.03 cent left; the call is estimated at ~0.05 cent (1000 output tokens of gpt-6-luna).
        create(:crm_ai_usage, account: account, cost_cents: 9_999.97)
      end

      it_behaves_like 'a blocked call', :over_budget, 'blocked_budget'
    end

    context 'when the account has no key' do
      it_behaves_like 'a blocked call', :provider_missing, 'blocked_provider'
    end

    it 'reports why a call would be blocked without recording anything' do
      setting.update!(enabled: false)

      expect { expect(client.blocked_reason).to eq(:disabled) }.not_to change(CrmAiUsage, :count)
    end
  end

  describe 'budget reservation' do
    before do
      register_provider_key
      stub_provider_chat
    end

    it 'counts calls still running as spent' do
      create(:crm_ai_usage, account: account, status: 'pending', cost_cents: 9_999.97)

      result = client.chat(prompt: 'Oi')

      expect(result.blocked_reason).to eq(:over_budget)
    end

    it 'holds the estimate while the call runs and settles the same row with the real cost' do
      stub_llm_builder(1_200, 300)
      seen = nil
      reply = RubyLLM::Message.new(role: :assistant, content: 'Das 9h às 18h.', input_tokens: 1_200, output_tokens: 300)
      allow(llm).to receive(:ask) do |prompt|
        seen = CrmAiUsage.where(account_id: account.id).pluck(:status, :cost_cents)
        llm_messages.push(RubyLLM::Message.new(role: :user, content: prompt), reply)
        reply
      end

      result = nil
      expect { result = client.chat(prompt: 'Qual o horário?', max_tokens: 400) }.to change(CrmAiUsage, :count).by(1)

      expect(seen.size).to eq(1)
      expect(seen.first.first).to eq('pending')
      expect(seen.first.last).to be_positive
      expect(result.usage.reload).to have_attributes(status: 'ok', cost_cents: BigDecimal('0.027'))
    end

    it 'lets the second of two concurrent calls see the first reservation' do
      stub_llm_reply
      estimate = client.send(:estimate_cents, { history: [], prompt: 'Oi', system: nil, tools: [], max_tokens: nil })
      create(:crm_ai_usage, account: account, status: 'ok', cost_cents: 10_000 - (estimate * 1.5))

      first_reason, first_row = client.send(:reserve, estimate)
      second_reason, second_row = described_class.new(account: account, feature: 'agent').send(:reserve, estimate)

      expect([first_reason, first_row&.status]).to eq([nil, 'pending'])
      expect([second_reason, second_row]).to eq([:over_budget, nil])
    end

    it 'releases the reservation when the call raises a programming error' do
      stub_llm_builder(0, 0)
      allow(llm).to receive(:ask).and_raise(NoMethodError, 'boom')

      expect { client.chat(prompt: 'Oi') }.to raise_error(NoMethodError)
      expect(CrmAiUsage.last).to have_attributes(status: 'error', error_code: 'internal', cost_cents: 0)
    end
  end

  describe 'successful calls' do
    before do
      register_provider_key
      stub_provider_chat
    end

    it 'returns the answer and records tokens, cost and latency without the text' do
      stub_llm_reply
      result = client.chat(prompt: 'Qual o horário?', system: 'Você é um assistente.', temperature: 0.2, max_tokens: 400)

      expect(result).to have_attributes(ok?: true, content: 'Olá! Posso ajudar?', tool_calls: [])
      expect(result.usage).to have_attributes(
        status: 'ok', feature: 'agent', provider: 'openai', model: 'gpt-6-luna', input_tokens: 1_200, output_tokens: 300,
        cost_cents: BigDecimal('0.027'), error_code: nil, source_type: 'CrmAiSetting', source_id: setting.id,
        conversation_id: conversation.id, account_id: account.id
      )
      expect(result.usage.latency_ms).to be >= 0
      expect(CrmAiUsage.column_names).not_to include('prompt', 'response', 'content')
    end

    it 'links the call to the background run that makes it, and only to it' do
      stub_llm_reply
      outside = client.chat(prompt: 'Qual o horário?')
      inside = nil
      CrmAiBackgroundRun.track(account: account, kind: 'self_learning') { inside = client.chat(prompt: 'Qual o horário?') }

      run = CrmAiBackgroundRun.last
      expect(inside.usage.background_run_id).to eq(run.id)
      expect(outside.usage.background_run_id).to be_nil
      expect(run).to have_attributes(status: 'ok', calls: 1, input_tokens: 1_200, output_tokens: 300, cost_cents: BigDecimal('0.027'))
    end

    it 'sends the system prompt, temperature and output limit to the provider' do
      stub_llm_reply
      client.chat(prompt: 'Qual o horário?', system: 'Você é um assistente.', temperature: 0.2, max_tokens: 400)

      expect(llm).to have_received(:with_instructions).with('Você é um assistente.')
      expect(llm).to have_received(:with_temperature).with(0.2)
      expect(llm).to have_received(:with_max_output_tokens).with(400)
      expect(llm).to have_received(:ask).with('Qual o horário?')
    end

    it 'replays the history and completes when there is no new prompt' do
      stub_llm_reply
      result = client.chat(messages: [{ role: 'user', content: 'Oi' }, { 'role' => 'assistant', 'content' => 'Olá' },
                                      { role: :user, content: 'Preço?' }])

      expect(result).to be_ok
      expect(llm).to have_received(:add_message).exactly(3).times
      expect(llm).to have_received(:complete)
      expect(llm).not_to have_received(:ask)
      expect(llm).not_to have_received(:with_temperature)
    end

    it 'passes tools and returns the tool calls made during the call' do
      tool = Class.new(RubyLLM::Tool) { description 'Fixture tool' }
      call = RubyLLM::ToolCall.new(id: 'call-1', name: 'move_stage', arguments: { 'stage_id' => 3 })
      stub_llm_reply(tool_message: RubyLLM::Message.new(role: :assistant, content: '', tool_calls: { 'call-1' => call }))

      result = client.chat(prompt: 'Mova o lead', tools: [tool])

      expect(llm).to have_received(:with_tools).with(tool)
      expect(result.tool_calls).to eq([{ id: 'call-1', name: 'move_stage', arguments: { 'stage_id' => 3 } }])
    end

    it 'does not take an empty answer for a valid one, but still charges its tokens' do
      stub_llm_reply(content: '  ', input: 1_200, output: 300)
      result = client.chat(prompt: 'Qual o horário?', max_tokens: 20)

      expect(result).to have_attributes(ok?: false, error?: true, error_code: 'empty_reply', content: nil)
      expect(result.usage).to have_attributes(status: 'error', error_code: 'empty_reply', input_tokens: 1_200, output_tokens: 300,
                                              cost_cents: BigDecimal('0.027'))
      expect(CrmAiUsage.where(account: account).count).to eq(1)
    end

    it 'keeps as valid an answer that is only a tool call' do
      call = RubyLLM::ToolCall.new(id: 'call-1', name: 'move_stage', arguments: {})
      stub_llm_reply(content: '', tool_message: RubyLLM::Message.new(role: :assistant, content: '', tool_calls: { 'call-1' => call }))

      expect(client.chat(prompt: 'Mova o lead')).to have_attributes(ok?: true, content: '')
    end

    it 'runs without a budget: the account pays its own key' do
      setting.update!(monthly_budget_cents: nil)
      create(:crm_ai_usage, account: account, cost_cents: 50_000)
      stub_llm_reply

      expect(client.chat(prompt: 'Oi')).to be_ok
    end

    it 'uses the provider and model chosen for AI without an agent' do
      register_provider_key(provider: 'anthropic', model: 'claude-haiku-4-5')
      stub_llm_reply(input: 1_000, output: 1_000)

      result = client.chat(prompt: 'Oi')

      # claude-haiku-4-5: USD 1 + 5 per 1M tokens -> USD 0.006 -> 0.6 cent.
      expect(result.usage).to have_attributes(provider: 'anthropic', model: 'claude-haiku-4-5', cost_cents: BigDecimal('0.6'))
    end

    it 'leaves a thinking Gemini room to answer a call with a low limit' do
      register_provider_key(provider: 'gemini', model: 'gemini-2.5-flash')
      stub_llm_reply(content: '7', input: 500, output: 40)

      result = client.chat(prompt: 'Qual artigo?', max_tokens: 20)

      expect(result).to have_attributes(ok?: true, content: '7')
      expect(llm).to have_received(:with_max_output_tokens).with(20 + Crm::Ai::ModelOptions::REASONING_TOKENS)
    end

    it 'alerts once when the spending crosses the threshold' do
      create(:crm_ai_usage, account: account, cost_cents: 7_999.99)
      stub_llm_reply

      2.times { described_class.new(account: account, feature: 'agent').chat(prompt: 'Oi') }

      expect(CrmAiBudgetAlert.sole).to have_attributes(account: account, percent: 80)
    end

    it 'alerts once when the limit stops the calls' do
      create(:crm_ai_usage, account: account, cost_cents: 9_999.99)
      stub_llm_reply

      results = Array.new(2) { described_class.new(account: account, feature: 'agent').chat(prompt: 'Oi') }

      expect(results.map(&:blocked_reason)).to all(eq(:over_budget))
      expect(CrmAiBudgetAlert.sole).to have_attributes(percent: 100, spent_cents: BigDecimal('9999.99'))
    end
  end

  describe 'provider errors' do
    before do
      register_provider_key
      stub_provider_chat
      stub_llm_reply
    end

    {
      RubyLLM::RateLimitError.new('fixture') => 'rate_limited',
      RubyLLM::UnauthorizedError.new('fixture') => 'unauthorized',
      RubyLLM::ServiceUnavailableError.new('fixture') => 'provider_unavailable',
      RubyLLM::ModelNotFoundError.new('fixture') => 'model_not_found',
      Faraday::TimeoutError.new('fixture') => 'timeout',
      Faraday::ConnectionFailed.new('fixture') => 'connection_failed',
      RubyLLM::RateLimitError.new('You exceeded your current quota (insufficient_quota)') => 'payment_required',
      RubyLLM::BadRequestError.new('Your credit balance is too low') => 'payment_required',
      RubyLLM::Error.new('fixture') => 'provider_error'
    }.each do |error, code|
      it "records #{code} and returns a failure for #{error.class}" do
        allow(llm).to receive(:ask).and_raise(error)
        result = nil

        expect { result = client.chat(prompt: 'Oi') }.to change(CrmAiUsage, :count).by(1)

        expect(result).not_to be_ok
        expect(result).to be_error
        expect(result.error_code).to eq(code)
        expect(result.usage).to have_attributes(status: 'error', error_code: code, provider: 'openai', model: 'gpt-6-luna')
      end
    end

    # A 403 may be about the text of one conversation (a content filter), so the next call may work.
    { RubyLLM::UnauthorizedError.new('fixture') => true, RubyLLM::PaymentRequiredError.new('fixture') => true,
      RubyLLM::RateLimitError.new('insufficient_quota') => true, RubyLLM::RateLimitError.new('fixture') => false,
      RubyLLM::ForbiddenError.new('Your input was flagged') => false, Faraday::TimeoutError.new('fixture') => false }.each do |error, refused|
      it "#{refused ? 'ends' : 'does not end'} a reading of many conversations after #{error.class} (#{error.message})" do
        allow(llm).to receive(:ask).and_raise(error)
        result = client.chat(prompt: 'Oi')

        expect(result.refused?).to be(refused)
        expect(result.stops_reading?).to be(refused)
      end
    end

    it 'ends it also when an AI agent has another AI that works, as the reading does not use it' do
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      create(:crm_ai_agent, account: account, provider: 'anthropic', model: 'claude-haiku-4-5')
      allow(llm).to receive(:ask).and_raise(RubyLLM::UnauthorizedError.new('fixture'))

      expect(client.chat(prompt: 'Oi')).to have_attributes(refused?: true, stops_reading?: true)
      expect(Crm::Ai::Result.blocked(:provider_missing, usage: nil)).to be_stops_reading
    end

    describe 'with a reserve in the account' do
      before do
        gemini = create(:crm_ai_provider_key, account: account, provider: 'gemini')
        reserve = { provider: 'gemini', key_id: gemini.id, model: 'gemini-3.5-flash-lite' }
        setting.update!(ai_chain: [*setting.reload.ai_chain, reserve])
      end

      def providers_asked
        CrmAiUsage.order(:id).pluck(:provider)
      end

      it 'asks it when the AI chosen fails, whatever the reason' do
        allow(llm).to receive(:ask).and_raise(RubyLLM::ServerError.new('fixture'))

        expect(client.chat(prompt: 'Oi')).to have_attributes(ok?: false, refused?: false)
        expect(providers_asked).to eq(%w[openai gemini])
      end

      it 'does not ask it for work that is not worth another price' do
        allow(llm).to receive(:ask).and_raise(RubyLLM::ServerError.new('fixture'))

        expect(described_class.new(account: account, feature: 'contact_memory', reserves: false).chat(prompt: 'Oi')).not_to be_ok
        expect(providers_asked).to eq(%w[openai])
      end

      it 'does not ask it about a text the provider refused' do
        allow(llm).to receive(:ask).and_raise(RubyLLM::ContentFilterError.new('fixture'))

        expect(client.chat(prompt: 'Oi').error_code).to eq('content_filtered')
        expect(providers_asked).to eq(%w[openai])
      end

      it 'does not ask it after a tool ran, which would act twice' do
        call = RubyLLM::ToolCall.new(id: 'call-1', name: 'mover_cartao', arguments: {})
        allow(llm).to receive(:ask) do
          llm_messages << RubyLLM::Message.new(role: :assistant, content: '', tool_calls: { 'call-1' => call })
          raise RubyLLM::ServerError, 'fixture'
        end

        client.chat(prompt: 'Oi', tools: [Class.new(RubyLLM::Tool)])
        expect(providers_asked).to eq(%w[openai])
      end

      it 'does not ask it past the monthly limit' do
        create(:crm_ai_usage, account: account, cost_cents: 10_000)

        expect(client.chat(prompt: 'Oi').blocked_reason).to eq(:over_budget)
        expect(CrmAiUsage.where(status: 'blocked_budget').count).to eq(1)
      end
    end

    it 'records a configuration failure when the provider cannot build a chat' do
      allow(Crm::Ai::AccountProvider).to receive(:new).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap { |provider| allow(provider).to receive(:chat).and_return(nil) }
      end

      result = client.chat(prompt: 'Oi')

      expect(result.error_code).to eq('configuration')
      expect(result.usage.status).to eq('error')
    end
  end

  describe 'provider and model of the AI agent' do
    let(:ai_agent) { create(:crm_ai_agent, account: account, model: 'gpt-6-sol') }
    let(:client) { described_class.new(account: account, feature: 'agent', conversation: conversation, agent: ai_agent) }

    before do
      register_provider_key
      stub_provider_chat
      stub_llm_reply
    end

    it 'is used in the call, the cost and the usage record' do
      usage = client.chat(prompt: 'Oi').usage

      expect(client.provider.model).to eq('gpt-6-sol')
      expect(usage).to have_attributes(status: 'ok', provider: 'openai', model: 'gpt-6-sol')
      expect(usage.cost_cents).to eq(Crm::Ai::Pricing.cost_cents(model: 'gpt-6-sol', input_tokens: 1_200, output_tokens: 300))
      expect(usage.cost_cents).to be > Crm::Ai::Pricing.cost_cents(model: 'gpt-6-luna', input_tokens: 1_200, output_tokens: 300)
    end

    it 'counts in the budget: the estimate uses the price of that model' do
      # 0.5 cent left: enough for the model of AI without an agent, not for the one of the agent.
      create(:crm_ai_usage, account: account, cost_cents: 9_999.5)

      expect(client.chat(prompt: 'Oi').blocked_reason).to eq(:over_budget)
      expect(described_class.new(account: account, feature: 'agent').chat(prompt: 'Oi')).to be_ok
    end

    { 'openai' => 'gpt-6-sol', 'anthropic' => 'claude-haiku-4-5', 'gemini' => 'gemini-3.5-flash-lite' }.each do |provider, model|
      it "works with #{provider}, next to agents of other providers" do
        create(:crm_ai_provider_key, account: account, provider: provider) unless provider == 'openai'
        ai_agent.update!(provider: provider, model: model)

        expect(client.chat(prompt: 'Oi').usage).to have_attributes(status: 'ok', provider: provider, model: model)
      end
    end

    it 'never moves to another provider when its key is gone and there is no main AI' do
      setting.update!(ai_chain: [])
      create(:crm_ai_provider_key, account: account, provider: 'anthropic').tap do |key|
        ai_agent.update!(provider: 'anthropic', model: 'claude-haiku-4-5')
        key.destroy!
      end

      result = client.chat(prompt: 'Oi')

      expect(result.blocked_reason).to eq(:provider_missing)
      expect(result.usage).to have_attributes(status: 'blocked_provider', provider: nil, model: nil)
      expect(llm).not_to have_received(:ask)
    end

    it 'does not use a key of another account' do
      setting.update!(ai_chain: [])
      create(:crm_ai_provider_key, provider: 'gemini')
      ai_agent.assign_attributes(provider: 'gemini', model: 'gemini-3.5-flash-lite')

      expect(client.blocked_reason).to eq(:provider_missing)
    end

    it 'is not the choice of AI without an agent, even when the agent has none' do
      ai_agent.assign_attributes(provider: nil, model: nil)

      expect(client.blocked_reason).to eq(:provider_missing)
    end
  end

  describe 'provider and model without an agent in the call' do
    subject(:provider) { described_class.new(account: account, feature: 'reply_suggestion', conversation: conversation).provider }

    before { register_provider_key }

    it 'are the ones of the agent that answers in the conversation' do
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      create(:crm_ai_agent, account: account, provider: 'anthropic', model: 'claude-haiku-4-5')
        .crm_ai_agent_inboxes.create!(inbox: conversation.inbox)

      expect(provider).to have_attributes(provider: 'anthropic', model: 'claude-haiku-4-5', configured?: true)
    end

    it 'stay with that agent when its key is gone and there is no main AI' do
      setting.update!(ai_chain: [])
      create(:crm_ai_agent, account: account, provider: 'gemini', model: 'gemini-3.5-flash-lite')
        .crm_ai_agent_inboxes.create!(inbox: conversation.inbox)

      expect(provider).to have_attributes(provider: 'gemini', configured?: false)
    end

    it 'are the main AI of the account when no agent answers there' do
      choose_main_ai(account, 'openai', 'gpt-6-sol')

      expect(provider).to have_attributes(provider: 'openai', model: 'gpt-6-sol', configured?: true)
    end

    it 'are none without a main AI, even with a key saved and an old account model' do
      setting.reload.update!(ai_chain: [], provider: 'openai', model: 'gpt-6-sol')

      expect(provider).to have_attributes(provider: nil, model: nil, configured?: false)
    end

    it 'are the ones a screen chose, still with the account key' do
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
      chosen = Crm::Ai::AccountProvider.new(account, provider: 'anthropic', model: 'claude-haiku-4-5')
      client = described_class.new(account: account, feature: 'setup_assistant', provider: chosen)

      expect(client.provider).to have_attributes(provider: 'anthropic', model: 'claude-haiku-4-5', configured?: true)
      expect(client.blocked_reason).to be_nil
    end
  end

  describe '.account_blocked_reason' do
    it 'asks for a provider until an agent can run or there is a main AI' do
      expect(described_class.account_blocked_reason(account)).to eq(:provider_missing)

      create(:crm_ai_provider_key, account: account)
      expect(described_class.account_blocked_reason(account)).to eq(:provider_missing)

      ai_agent = create(:crm_ai_agent, account: account)
      expect(described_class.account_blocked_reason(account)).to be_nil

      ai_agent.destroy!
      choose_main_ai(account)
      expect(described_class.account_blocked_reason(account)).to be_nil

      setting.reload.update!(enabled: false)
      expect(described_class.account_blocked_reason(account)).to eq(:disabled)
    end
  end

  describe 'programming errors' do
    it 'rejects bad arguments' do
      expect { described_class.new(account: nil, feature: 'agent') }.to raise_error(ArgumentError)
      expect { described_class.new(account: account, feature: 'Bad Feature') }.to raise_error(ArgumentError)
      expect { described_class.new(account: account, feature: 'agent', conversation: create(:conversation)) }
        .to raise_error(ArgumentError, /another account/)
      expect { described_class.new(account: account, feature: 'agent', agent: create(:crm_ai_agent)) }
        .to raise_error(ArgumentError, /another account/)
      expect { client.chat }.to raise_error(ArgumentError)
      expect { client.chat(messages: [{ role: 'tool', content: 'x' }]) }.to raise_error(ArgumentError, /role/)
    end
  end

  describe 'network guard' do
    it 'cannot reach a real provider even without stubs' do
      register_provider_key

      expect { client.chat(prompt: 'Oi') }.to raise_error(WebMock::NetConnectNotAllowedError)
    end
  end
end
