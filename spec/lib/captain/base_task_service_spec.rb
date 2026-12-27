require 'rails_helper'

RSpec.describe Captain::BaseTaskService do
  include_context 'with the account AI'

  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  # Create a concrete test service class since BaseTaskService is abstract
  let(:test_service_class) do
    Class.new(described_class) do
      def perform
        { message: 'Test response' }
      end

      def event_name
        'test_event'
      end
    end
  end

  let(:service) { test_service_class.new(account: account, conversation_display_id: conversation.display_id) }

  before do
    # Stub captain enabled check to allow OSS specs to test base functionality
    # without enterprise module interference
    allow(account).to receive(:feature_enabled?).and_call_original
    allow(account).to receive(:feature_enabled?).with('captain_tasks').and_return(true)
  end

  describe '#perform' do
    it 'returns the expected result' do
      result = service.perform
      expect(result).to eq({ message: 'Test response' })
    end
  end

  describe '#event_name' do
    it 'raises NotImplementedError for base class' do
      base_service = described_class.new(account: account, conversation_display_id: conversation.display_id)
      expect { base_service.send(:event_name) }.to raise_error(NotImplementedError, /must implement #event_name/)
    end

    it 'returns custom event name in subclass' do
      expect(service.send(:event_name)).to eq('test_event')
    end
  end

  describe '#conversation' do
    it 'finds conversation by display_id' do
      expect(service.send(:conversation)).to eq(conversation)
    end

    it 'memoizes the conversation' do
      expect(account.conversations).to receive(:find_by).once.and_return(conversation)
      service.send(:conversation)
      service.send(:conversation)
    end
  end

  describe '#conversation_messages' do
    let(:message1) { create(:message, conversation: conversation, message_type: :incoming, content: 'Hello', created_at: 1.hour.ago) }
    let(:message2) { create(:message, conversation: conversation, message_type: :outgoing, content: 'Hi there', created_at: 30.minutes.ago) }
    let(:message3) { create(:message, conversation: conversation, message_type: :incoming, content: 'How are you?', created_at: 10.minutes.ago) }
    let(:private_message) { create(:message, conversation: conversation, message_type: :incoming, content: 'Private', private: true) }

    before do
      message1
      message2
      message3
      private_message
    end

    it 'returns messages in array format with role and content' do
      messages = service.send(:conversation_messages)

      expect(messages).to be_an(Array)
      expect(messages.length).to eq(3)
      expect(messages[0]).to eq({ role: 'user', content: 'Hello' })
      expect(messages[1]).to eq({ role: 'assistant', content: 'Hi there' })
      expect(messages[2]).to eq({ role: 'user', content: 'How are you?' })
    end

    it 'excludes private messages' do
      messages = service.send(:conversation_messages)
      contents = messages.pluck(:content)
      expect(contents).not_to include('Private')
    end

    it 'respects token limit' do
      # Create messages that collectively exceed token limit
      # Message validation max is 150000, so create multiple large messages
      10.times do |i|
        create(:message, conversation: conversation, message_type: :incoming,
                         content: 'a' * 100_000, created_at: i.minutes.ago)
      end

      messages = service.send(:conversation_messages)
      total_length = messages.sum { |m| m[:content].length }
      expect(total_length).to be <= Captain::BaseTaskService::TOKEN_LIMIT
    end

    it 'respects start_from offset for token counting' do
      # With a start_from offset, fewer messages should fit
      start_from = Captain::BaseTaskService::TOKEN_LIMIT - 100
      messages = service.send(:conversation_messages, start_from: start_from)

      total_length = messages.sum { |m| m[:content].length }
      expect(total_length).to be <= 100
    end
  end

  describe '#make_api_call' do
    let(:messages) { [{ role: 'system', content: 'Test' }, { role: 'user', content: 'Hello' }] }
    let(:mock_chat) { instance_double(RubyLLM::Chat) }
    let(:mock_context) { instance_double(RubyLLM::Context, chat: mock_chat) }
    let(:mock_response) { instance_double(RubyLLM::Message, content: 'Response', tokens: RubyLLM::Tokens.new(input: 10, output: 20)) }

    before do
      stub_account_context(mock_context)
      allow(mock_chat).to receive(:with_instructions)
      allow(mock_chat).to receive(:with_thinking).and_return(mock_chat)
      allow(mock_chat).to receive(:ask).and_return(mock_response)
    end

    context 'when captain_tasks is disabled' do
      before do
        allow(account).to receive(:feature_enabled?).with('captain_tasks').and_return(false)
      end

      it 'returns disabled error' do
        result = service.send(:make_api_call, messages: messages)

        expect(result[:error]).to eq(I18n.t('captain.disabled'))
        expect(result[:error_code]).to eq(403)
      end

      it 'does not make API call' do
        expect(mock_context).not_to receive(:chat)
        service.send(:make_api_call, messages: messages)
      end
    end

    context 'when the account has no API key' do
      before { CrmAiProviderKey.sole.destroy! }

      it 'returns api key missing error' do
        result = service.send(:make_api_call, messages: messages)

        expect(result[:error]).to eq(I18n.t('captain.api_key_missing'))
        expect(result[:error]).to include('AI settings')
        expect(result[:error_code]).to eq(401)
      end

      it 'does not make API call' do
        expect(mock_context).not_to receive(:chat)
        service.send(:make_api_call, messages: messages)
      end

      it 'never falls back to the old instance key' do
        create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'fixture-instance-key')

        expect(service.send(:make_api_call, messages: messages)[:error_code]).to eq(401)
      end
    end

    context 'when the account chose another provider for AI without an agent' do
      before do
        create(:crm_ai_provider_key, account: account, provider: 'anthropic')
        ai_setting.update!(agentless_provider: 'anthropic', agentless_model: 'claude-haiku-4-5')
      end

      it 'uses that provider and model' do
        expect(mock_context).to receive(:chat).with(model: 'claude-haiku-4-5', provider: :anthropic, assume_model_exists: true)
                                              .and_return(mock_chat)

        service.send(:make_api_call, feature: 'editor', messages: messages)
      end
    end

    context 'when an AI agent answers in the conversation' do
      before do
        create(:crm_ai_provider_key, account: account, provider: 'anthropic')
        create(:crm_ai_agent, account: account, provider: 'anthropic', model: 'claude-sonnet-5').crm_ai_agent_inboxes.create!(inbox: inbox)
      end

      it 'uses the provider and model of that agent' do
        expect(mock_context).to receive(:chat).with(model: 'claude-sonnet-5', provider: :anthropic, assume_model_exists: true)
                                              .and_return(mock_chat)

        service.send(:make_api_call, feature: 'editor', messages: messages)
      end
    end

    context 'when the account has a reserve' do
      let(:gemini) { create(:crm_ai_provider_key, account: account, provider: 'gemini') }

      before { ai_setting.update!(ai_chain: [{ provider: 'gemini', key_id: gemini.id, model: 'gemini-3.5-flash-lite' }]) }

      it 'asks it when the provider chosen fails, and remembers the refused key' do
        answers = [-> { raise RubyLLM::UnauthorizedError, 'fixture' }, -> { mock_response }]
        allow(mock_chat).to receive(:ask) { answers.shift.call }

        expect(service.send(:make_api_call, messages: messages)[:message]).to eq('Response')
        expect(mock_context).to have_received(:chat).with(model: 'gemini-3.5-flash-lite', provider: :gemini, assume_model_exists: true)
        expect(CrmAiProviderKey.find_by(provider: 'openai').last_error_code).to eq('unauthorized')
      end

      it 'does not ask it for an error of the app' do
        allow(mock_chat).to receive(:ask).once.and_raise(ArgumentError, 'fixture')

        expect(service.send(:make_api_call, messages: messages)[:error]).to eq('fixture')
      end
    end

    context 'when nothing was chosen for AI without an agent' do
      before { ai_setting.update!(agentless_provider: nil) }

      it 'makes no call, even with a key saved' do
        expect(mock_context).not_to receive(:chat)

        expect(service.send(:make_api_call, messages: messages)[:error_code]).to eq(401)
      end
    end

    context 'when the key has its own OpenAI address' do
      before do
        allow(Integrations::ExternalContactLookup::EndpointPolicy).to receive(:violation).and_return(nil)
        CrmAiProviderKey.sole.update!(api_base_url: 'https://llm.example.com/v1')
      end

      it 'sends the model as it is and skips the Responses API' do
        ai_setting.update!(agentless_model: 'gpt-account-model')
        expect(mock_context).to receive(:chat).with(model: 'gpt-account-model', provider: :openai, assume_model_exists: true)
                                              .and_return(mock_chat)

        service.send(:make_api_call, feature: 'editor', messages: messages)
      end
    end

    it 'instruments the LLM call' do
      expect(service).to receive(:instrument_llm_call).and_call_original
      service.send(:make_api_call, messages: messages)
    end

    it 'uses the model chosen by the account for the request and instrumentation, not the one of the feature' do
      account.update!(captain_models: { 'editor' => 'gpt-5.1' })

      expect(mock_context).to receive(:chat).with(model: 'gpt-5.2', protocol: :responses).and_return(mock_chat)
      expect(service).to receive(:instrument_llm_call).with(hash_including(model: 'gpt-5.2', feature_name: 'test_event')).and_call_original

      service.send(:make_api_call, feature: 'editor', messages: messages)
    end

    it 'returns formatted response with tokens' do
      result = service.send(:make_api_call, messages: messages)

      expect(result[:message]).to eq('Response')
      expect(result[:usage]['prompt_tokens']).to eq(10)
      expect(result[:usage]['completion_tokens']).to eq(20)
      expect(result[:usage]['total_tokens']).to eq(30)
    end

    it 'returns parsed content for structured responses' do
      schema = Class.new(Schematist::Schema) do
        boolean :complete
      end
      response = RubyLLM::Message.new(
        role: :assistant,
        content: '{"complete":true}',
        input_tokens: 10,
        output_tokens: 20
      )
      expect(mock_chat).to receive(:with_schema).with(schema)
      allow(mock_chat).to receive(:ask).and_return(response)

      result = service.send(:make_api_call, messages: messages, schema: schema)

      expect(result[:message]).to eq('complete' => true)
    end
  end

  describe 'chat setup' do
    let(:mock_chat) { instance_double(RubyLLM::Chat) }
    let(:mock_context) { instance_double(RubyLLM::Context, chat: mock_chat) }
    let(:mock_response) { instance_double(RubyLLM::Message, content: 'Response', tokens: RubyLLM::Tokens.new(input: 10, output: 20)) }

    before do
      stub_account_context(mock_context)
    end

    context 'with system instructions' do
      let(:messages) { [{ role: 'system', content: 'You are helpful' }, { role: 'user', content: 'Hello' }] }

      it 'applies system instructions to chat' do
        expect(mock_chat).to receive(:with_instructions).with('You are helpful')
        expect(mock_chat).to receive(:ask).with('Hello').and_return(mock_response)

        service.send(:make_api_call, messages: messages)
      end
    end

    context 'with conversation history' do
      let(:messages) do
        [
          { role: 'system', content: 'You are helpful' },
          { role: 'user', content: 'First message' },
          { role: 'assistant', content: 'First response' },
          { role: 'user', content: 'Second message' }
        ]
      end

      it 'adds conversation history before asking' do
        expect(mock_chat).to receive(:with_instructions).with('You are helpful')
        expect(mock_chat).to receive(:add_message).with(role: :user, content: 'First message').ordered
        expect(mock_chat).to receive(:add_message).with(role: :assistant, content: 'First response').ordered
        expect(mock_chat).to receive(:ask).with('Second message').and_return(mock_response)

        service.send(:make_api_call, messages: messages)
      end
    end

    context 'with single message' do
      let(:messages) { [{ role: 'system', content: 'You are helpful' }, { role: 'user', content: 'Hello' }] }

      it 'does not add conversation history' do
        expect(mock_chat).to receive(:with_instructions).with('You are helpful')
        expect(mock_chat).not_to receive(:add_message)
        expect(mock_chat).to receive(:ask).with('Hello').and_return(mock_response)

        service.send(:make_api_call, messages: messages)
      end
    end
  end

  describe 'error handling' do
    let(:messages) { [{ role: 'user', content: 'Hello' }] }
    let(:error) { StandardError.new('API Error') }
    let(:exception_tracker) { instance_double(ChatwootExceptionTracker) }

    before do
      stub_account_context(error: error)
      allow(ChatwootExceptionTracker).to receive(:new).with(error, account: account).and_return(exception_tracker)
      allow(exception_tracker).to receive(:capture_exception)
    end

    # The key is the account's own: its errors are logged, not reported as app errors.
    it 'logs account key errors without reporting them' do
      expect(ChatwootExceptionTracker).not_to receive(:new)
      expect(Rails.logger).to receive(:error).with(/\[LLM\] account=#{account.id} StandardError: API Error/)

      service.send(:make_api_call, messages: messages)
    end

    it 'returns error response' do
      result = service.send(:make_api_call, messages: messages)

      expect(result[:error]).to eq('API Error')
      expect(result[:request_messages]).to eq(messages)
    end
  end

  describe '#llm_credential' do
    let(:task_services) do
      task = { account: account, conversation_display_id: conversation.display_id }
      follow_up_context = { 'event_name' => 'professional', 'original_context' => 'Original text', 'last_response' => 'Last response' }

      [
        Captain::RewriteService.new(content: 'Text', operation: 'improve', **task),
        Captain::SummaryService.new(**task),
        Captain::ReplySuggestionService.new(user: create(:user, account: account), **task),
        Captain::FollowUpService.new(follow_up_context: follow_up_context, user_message: 'Make it shorter', **task),
        Captain::CsatUtilityAnalysisService.new(account: account, message: 'Test message', language: 'en', baseline: {})
      ]
    end

    it 'uses the account key' do
      expect(service.send(:llm_credential)).to eq(source: :account)
    end

    it 'ignores the key of an old OpenAI integration in every service' do
      create(:integrations_hook, :openai, account: account, settings: { 'api_key' => 'fixture-hook-key' })

      task_services.each { |task| expect(task.send(:llm_credential)).to eq(source: :account) }
    end

    context 'when the account has no API key' do
      before do
        CrmAiProviderKey.sole.destroy!
        create(:installation_config, name: 'CAPTAIN_OPEN_AI_API_KEY', value: 'fixture-instance-key')
      end

      it 'returns nil, even with an old instance key' do
        expect(service.send(:llm_credential)).to be_nil
      end

      it 'returns nil, even with an old OpenAI integration' do
        create(:integrations_hook, :openai, account: account, settings: { 'api_key' => 'fixture-hook-key' })

        task_services.each { |task| expect(task.send(:llm_credential)).to be_nil }
      end
    end
  end

  describe '#prompt_from_file' do
    it 'reads prompt from file' do
      service
      prompt_path = instance_double(Pathname, read: 'Test prompt content')
      allow(Rails.root).to receive(:join).with('lib/integrations/openai/openai_prompts', 'test.liquid').and_return(prompt_path)

      expect(service.send(:prompt_from_file, 'test')).to eq('Test prompt content')
    end
  end

  describe '#extract_original_context' do
    it 'returns the most recent user message' do
      messages = [
        { role: 'user', content: 'First question' },
        { role: 'assistant', content: 'First response' },
        { role: 'user', content: 'Follow-up question' }
      ]

      result = service.send(:extract_original_context, messages)
      expect(result).to eq('Follow-up question')
    end

    it 'returns nil when no user messages exist' do
      messages = [
        { role: 'system', content: 'System prompt' },
        { role: 'assistant', content: 'Response' }
      ]

      result = service.send(:extract_original_context, messages)
      expect(result).to be_nil
    end

    it 'returns the only user message when there is just one' do
      messages = [
        { role: 'system', content: 'System prompt' },
        { role: 'user', content: 'Single question' }
      ]

      result = service.send(:extract_original_context, messages)
      expect(result).to eq('Single question')
    end
  end
end
