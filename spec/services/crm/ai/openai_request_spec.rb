require 'rails_helper'

# The body each kind of model gets, with the provider faked over HTTP (no paid call).
RSpec.describe 'CRM AI request sent to the provider' do # rubocop:disable RSpec/DescribeClass
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:model) { 'gpt-6-luna' }
  let(:api_base_url) { nil }
  let(:responses_url) { 'https://api.openai.com/v1/responses' }
  let(:completions_url) { 'https://api.openai.com/v1/chat/completions' }
  let(:client) { Crm::Ai::Client.new(account: account, feature: 'reply_suggestion') }
  let(:bodies) { [] }
  let(:tool) do
    Class.new(RubyLLM::Tool) do
      description 'Saves the result of the visit'
      parameter :result, type: 'string', description: 'Result'

      def name = 'finish_fixture'
      def execute(result:) = "saved #{result}"
    end
  end

  before do
    allow(Integrations::ExternalContactLookup::EndpointPolicy).to receive(:violation).and_return(nil)
    allow(Resolv).to receive(:getaddresses).and_return(['93.184.215.14'])
    create(:crm_ai_provider_key, account: account, provider: 'openai', api_base_url: api_base_url)
    create(:crm_ai_setting, :active, account: account, agentless_provider: 'openai', agentless_model: model)
  end

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def response_body(*output)
    { id: 'resp_fixture', object: 'response', status: 'completed', model: model, output: output,
      usage: { input_tokens: 120, output_tokens: 30, total_tokens: 150 } }
  end

  def text_item(text)
    { type: 'message', id: 'msg_fixture', role: 'assistant', status: 'completed',
      content: [{ type: 'output_text', text: text, annotations: [] }] }
  end

  def stub_responses(*answers)
    replies = answers.map { |answer| { status: 200, body: answer.to_json, headers: { 'Content-Type' => 'application/json' } } }
    stub_request(:post, responses_url).with { |request| bodies << JSON.parse(request.body) }.to_return(*replies)
  end

  def stub_completions(url = completions_url)
    answer = { id: 'chatcmpl-fixture', object: 'chat.completion', model: model,
               choices: [{ index: 0, finish_reason: 'stop', message: { role: 'assistant', content: 'Olá!' } }],
               usage: { prompt_tokens: 120, completion_tokens: 30, total_tokens: 150 } }
    stub_request(:post, url).with { |request| bodies << JSON.parse(request.body) }
                            .to_return(status: 200, body: answer.to_json, headers: { 'Content-Type' => 'application/json' })
  end

  def ask(**)
    client.chat(prompt: 'Vocês entregam?', system: 'Responda curto.', temperature: 0.4, max_tokens: 600, **)
  end

  %w[gpt-6-luna gpt-6.1-terra gpt-6-sol gpt-5.6-luna gpt-5.6-terra gpt-5.6-sol gpt-5.5 gpt-5.4 gpt-5.4-mini gpt-5.2 gpt-5.1].each do |name|
    context "with #{name}, which can answer without reasoning" do
      let(:model) { name }

      it 'turns reasoning off, so the temperature is accepted' do
        stub_responses(response_body(text_item('Entregamos sim.')))

        result = ask

        expect(result).to have_attributes(ok?: true, content: 'Entregamos sim.')
        expect(result.usage).to have_attributes(status: 'ok', input_tokens: 120, output_tokens: 30)
        expect(bodies.sole).to include('model' => name, 'reasoning' => { 'effort' => 'none' }, 'temperature' => 0.4,
                                       'max_output_tokens' => 600, 'store' => false)
        expect(bodies.sole.keys).not_to include('messages', 'max_tokens', 'max_completion_tokens', 'reasoning_effort')
      end
    end
  end

  { 'gpt-6.1-sol' => 'low', 'gpt-6-astra' => 'low', 'gpt-5' => 'minimal', 'gpt-5-mini' => 'minimal' }.each do |name, effort|
    context "with #{name}, which always reasons" do
      let(:model) { name }

      it 'sends no temperature and leaves room for the reasoning in the output limit' do
        stub_responses(response_body(text_item('Entregamos sim.')))

        expect(ask).to be_ok
        expect(bodies.sole).to include('reasoning' => { 'effort' => effort }, 'max_output_tokens' => 4_600)
        expect(bodies.sole).not_to have_key('temperature')
      end

      it 'counts that room in the estimate held from the budget' do
        estimate = client.send(:estimate_cents, { history: [], prompt: '', system: nil, tools: [], max_tokens: 600 })

        expect(estimate).to eq(Crm::Ai::Pricing.cost_cents(model: name, input_tokens: 0, output_tokens: 4_600))
      end
    end
  end

  %w[gpt-6-luna gpt-6.1-sol].each do |name|
    context "with #{name} and tools" do
      let(:model) { name }

      it 'runs the tool and sends its result back' do
        call = { type: 'function_call', id: 'fc_fixture', call_id: 'call_fixture', name: 'finish_fixture',
                 arguments: { result: 'done' }.to_json, status: 'completed' }
        stub_responses(response_body(call), response_body(text_item('Pronto.')))

        result = ask(tools: [tool])

        expect(result).to have_attributes(ok?: true, content: 'Pronto.')
        expect(result.tool_calls.sole).to include(name: 'finish_fixture', arguments: { 'result' => 'done' })
        expect(bodies.first['tools'].sole).to include('type' => 'function', 'name' => 'finish_fixture')
        expect(bodies.last['input']).to include(a_hash_including('type' => 'function_call_output', 'call_id' => 'call_fixture',
                                                                 'output' => 'saved done'))
      end
    end
  end

  it 'replays the history of the conversation' do
    stub_responses(response_body(text_item('R$ 10.')))

    client.chat(messages: [{ role: 'user', content: 'Oi' }, { role: 'assistant', content: 'Olá' }, { role: 'user', content: 'Preço?' }],
                system: 'Responda curto.')

    expect(bodies.sole['input'].pluck('role')).to eq(%w[user assistant user])
    expect(bodies.sole).not_to have_key('temperature')
  end

  context 'with a model that does not reason' do
    let(:model) { 'gpt-4o-mini' }

    it 'keeps the usual call' do
      stub_completions

      expect(ask).to have_attributes(ok?: true, content: 'Olá!')
      expect(bodies.sole).to include('temperature' => 0.4, 'max_completion_tokens' => 600)
      expect(bodies.sole.keys).not_to include('max_tokens', 'reasoning_effort')
    end
  end

  context 'with a model that is not in the list' do
    let(:model) { 'gpt-9-fixture' }

    it 'sends no temperature: it may be refused' do
      stub_completions

      expect(ask).to be_ok
      expect(bodies.sole).not_to have_key('temperature')
    end
  end

  context "with the account's own API address" do
    let(:api_base_url) { 'https://llm.example.com/v1' }

    it 'keeps the usual call and sends no temperature to a model that may be reasoning' do
      stub_completions('https://llm.example.com/v1/chat/completions')

      expect(ask).to be_ok
      expect(bodies.sole.keys).not_to include('temperature', 'reasoning_effort')
    end

    context 'when the model is not from OpenAI' do
      let(:model) { 'llama-fixture' }

      it 'sends the temperature' do
        stub_completions('https://llm.example.com/v1/chat/completions')

        expect(ask).to be_ok
        expect(bodies.sole).to include('temperature' => 0.4)
      end
    end
  end

  describe 'the connection test' do
    it 'sends a request the default model accepts' do
      stub_responses(response_body(text_item('OK')))

      provider = Crm::Ai::AccountProvider.without_agent(account)

      expect(provider.test_connection).to be_nil
      expect(bodies.sole).to include('max_output_tokens' => 16, 'reasoning' => { 'effort' => 'none' })
    end
  end

  it 'logs the parameter the provider refused, never the message' do
    allow(Rails.logger).to receive(:warn)
    error = { error: { message: 'Vocês entregam?', type: 'invalid_request_error', code: 'unsupported_parameter', param: 'temperature' } }
    stub_request(:post, responses_url).to_return(status: 400, body: error.to_json, headers: { 'Content-Type' => 'application/json' })

    expect(ask.error_code).to eq('bad_request')
    expect(Rails.logger).to have_received(:warn).with(/RubyLLM::BadRequestError unsupported_parameter temperature\z/)
    expect(Rails.logger).not_to have_received(:warn).with(/entregam/)
  end
end
