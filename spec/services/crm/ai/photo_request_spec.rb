require 'rails_helper'

# How a photo of the customer reaches each provider, faked over HTTP (no paid call).
RSpec.describe 'CRM AI request with a photo' do # rubocop:disable RSpec/DescribeClass
  include_context 'with CRM AI account key encryption'

  let(:account) { create(:account) }
  let(:photo) { Crm::Ai::Photo.from(KnowledgeFileHelpers::PNG) }
  let(:base64) { Base64.strict_encode64(photo.bytes) }
  let(:bodies) { [] }

  before do
    allow(Integrations::ExternalContactLookup::EndpointPolicy).to receive(:violation).and_return(nil)
    allow(Resolv).to receive(:getaddresses).and_return(['93.184.215.14'])
  end

  around do |example|
    WebMock.disable_net_connect!
    example.run
  ensure
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  def ask(provider, model, url, answer)
    create(:crm_ai_provider_key, account: account, provider: provider)
    create(:crm_ai_setting, :active, account: account, agentless_provider: provider, agentless_model: model)
    stub_request(:post, url).with { |request| bodies << request.body }
                            .to_return(status: 200, body: answer.to_json, headers: { 'Content-Type' => 'application/json' })
    Crm::Ai::Client.new(account: account, feature: 'reply_suggestion')
                   .chat(messages: [{ role: 'user', content: 'Tem esse?', images: [photo] }], system: 'Responda curto.', max_tokens: 600)
  end

  it 'goes with its text to OpenAI' do
    answer = { id: 'r', object: 'response', status: 'completed', model: 'gpt-6-luna', usage: { input_tokens: 120, output_tokens: 30 },
               output: [{ type: 'message', id: 'm', role: 'assistant', status: 'completed',
                          content: [{ type: 'output_text', text: 'Tem sim.', annotations: [] }] }] }

    expect(ask('openai', 'gpt-6-luna', 'https://api.openai.com/v1/responses', answer)).to have_attributes(ok?: true, content: 'Tem sim.')
    expect(bodies.sole).to include('Tem esse?', "data:image/jpeg;base64,#{base64}", 'input_image')
  end

  it 'goes with its text to Anthropic' do
    answer = { id: 'm', type: 'message', role: 'assistant', model: 'claude-haiku-5-5', stop_reason: 'end_turn',
               content: [{ type: 'text', text: 'Tem sim.' }], usage: { input_tokens: 120, output_tokens: 30 } }

    expect(ask('anthropic', 'claude-haiku-5-5', %r{api\.anthropic\.com/v1/messages}, answer)).to be_ok
    source = JSON.parse(bodies.sole)['messages'].sole['content'].find { |part| part['type'] == 'image' }['source']
    expect(source).to eq('type' => 'base64', 'media_type' => 'image/jpeg', 'data' => base64)
  end

  it 'goes with its text to Gemini' do
    answer = { candidates: [{ content: { role: 'model', parts: [{ text: 'Tem sim.' }] }, finishReason: 'STOP' }],
               usageMetadata: { promptTokenCount: 120, candidatesTokenCount: 30 } }
    model = Crm::Ai::AccountProvider.default_model_for('gemini')

    expect(ask('gemini', model, /generativelanguage\.googleapis\.com/, answer)).to be_ok
    data = JSON.parse(bodies.sole)['contents'].sole['parts'].filter_map { |part| part['inline_data'] || part['inlineData'] }.sole
    expect(data.values).to contain_exactly('image/jpeg', base64)
  end

  it 'is counted in the estimate held from the budget' do
    create(:crm_ai_provider_key, account: account, provider: 'openai')
    create(:crm_ai_setting, :active, account: account, agentless_provider: 'openai', agentless_model: 'gpt-6-luna')
    client = Crm::Ai::Client.new(account: account, feature: 'reply_suggestion')
    request = { prompt: nil, system: nil, tools: [], max_tokens: 600, history: [{ role: 'user', content: '', images: [photo] }] }

    expect(client.send(:estimate_cents, request)).to be >
                                                     client.send(:estimate_cents, request.merge(history: [{ role: 'user', content: '', images: [] }]))
  end
end
