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
  def register_provider_key(model: 'gpt-6-luna')
    setting.update!(api_key: 'fixture-provider-key', model: model)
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
        # 0.2 cent left; the call is estimated at ~0.3 cents (1000 output tokens of gpt-6-luna).
        create(:crm_ai_usage, account: account, cost_cents: 9_999.8)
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
      create(:crm_ai_usage, account: account, status: 'pending', cost_cents: 9_999.8)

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
      expect(result.usage.reload).to have_attributes(status: 'ok', cost_cents: BigDecimal('0.162'))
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
        cost_cents: BigDecimal('0.162'), error_code: nil, source_type: 'CrmAiSetting', source_id: setting.id,
        conversation_id: conversation.id, account_id: account.id
      )
      expect(result.usage.latency_ms).to be >= 0
      expect(CrmAiUsage.column_names).not_to include('prompt', 'response', 'content')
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

    it 'runs without a budget: the account pays its own key' do
      setting.update!(monthly_budget_cents: nil)
      create(:crm_ai_usage, account: account, cost_cents: 50_000)
      stub_llm_reply

      expect(client.chat(prompt: 'Oi')).to be_ok
    end

    it 'uses the provider and model chosen in the account settings' do
      setting.update!(provider: 'anthropic', model: 'claude-haiku-4-5', api_key: 'fixture-anthropic-key')
      stub_llm_reply(input: 1_000, output: 1_000)

      result = client.chat(prompt: 'Oi')

      # claude-haiku-4-5: USD 1 + 5 per 1M tokens -> USD 0.006 -> 3.6 BRL cents.
      expect(result.usage).to have_attributes(provider: 'anthropic', model: 'claude-haiku-4-5', cost_cents: BigDecimal('3.6'))
    end

    it 'alerts once when the spending crosses the threshold' do
      allow(Rails.configuration.dispatcher).to receive(:dispatch)
      create(:crm_ai_usage, account: account, cost_cents: 7_999.9)
      stub_llm_reply

      2.times { described_class.new(account: account, feature: 'agent').chat(prompt: 'Oi') }

      expect(Rails.configuration.dispatcher).to have_received(:dispatch)
        .with(Events::Types::CRM_AI_BUDGET_THRESHOLD_REACHED, anything, hash_including(account: account)).once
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

    it 'records a configuration failure when the provider cannot build a chat' do
      allow(Crm::Ai::AccountProvider).to receive(:new).and_wrap_original do |original, *args, **options|
        original.call(*args, **options).tap { |provider| allow(provider).to receive(:chat).and_return(nil) }
      end

      result = client.chat(prompt: 'Oi')

      expect(result.error_code).to eq('configuration')
      expect(result.usage.status).to eq('error')
    end
  end

  describe 'model of the AI agent' do
    let(:client) { described_class.new(account: account, feature: 'agent', conversation: conversation, model: 'gpt-6-sol') }

    before do
      register_provider_key(model: nil)
      stub_provider_chat
      stub_llm_reply
    end

    it 'is the model used in the call, the cost and the usage record' do
      usage = client.chat(prompt: 'Oi').usage

      expect(client.provider.model).to eq('gpt-6-sol')
      expect(usage).to have_attributes(status: 'ok', provider: 'openai', model: 'gpt-6-sol')
      expect(usage.cost_cents).to eq(Crm::Ai::Pricing.cost_cents(model: 'gpt-6-sol', input_tokens: 1_200, output_tokens: 300))
      expect(usage.cost_cents).to be > Crm::Ai::Pricing.cost_cents(model: 'gpt-6-luna', input_tokens: 1_200, output_tokens: 300)
    end

    it 'counts in the budget: the estimate uses the price of that model' do
      # 0.5 cent left: enough for the default model, not for the one of the agent.
      create(:crm_ai_usage, account: account, cost_cents: 9_999.5)

      expect(client.chat(prompt: 'Oi').blocked_reason).to eq(:over_budget)
      expect(described_class.new(account: account, feature: 'agent').chat(prompt: 'Oi')).to be_ok
    end
  end

  describe 'model without an agent' do
    let(:provider) { described_class.new(account: account, feature: 'reply_suggestion').provider }

    it 'is the default of the provider, even when the account still has an old model saved' do
      setting.update!(model: 'gpt-6-sol')

      expect(provider.model).to eq('gpt-6-luna')
    end

    it 'is the one the account set for its own API address' do
      allow(Integrations::ExternalContactLookup::EndpointPolicy).to receive(:violation).and_return(nil)
      setting.update!(api_base_url: 'https://llm.example.com/v1', model: 'llama-fixture')

      expect(provider.model).to eq('llama-fixture')
    end
  end

  describe 'programming errors' do
    it 'rejects bad arguments' do
      expect { described_class.new(account: nil, feature: 'agent') }.to raise_error(ArgumentError)
      expect { described_class.new(account: account, feature: 'Bad Feature') }.to raise_error(ArgumentError)
      expect { described_class.new(account: account, feature: 'agent', conversation: create(:conversation)) }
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
