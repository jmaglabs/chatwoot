require 'rails_helper'

RSpec.describe Captain::ConversationClassifierService do
  subject(:classifier) { described_class.new(conversation: conversation) }

  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:endpoint) { 'https://api.openai.com/v1/responses' }

  include_context 'with CRM AI account key encryption'

  before do
    create(:crm_ai_setting, :with_api_key, account: account, enabled: true)
    create(:message, account: account, inbox: conversation.inbox, conversation: conversation, message_type: :incoming,
                     content: 'Fui cobrado duas vezes')
  end

  def stub_answer(content)
    stub_request(:post, endpoint).to_return(
      status: 200, headers: { 'Content-Type' => 'application/json' },
      body: { id: 'resp_1', model: 'gpt-6-luna', status: 'completed',
              output: [{ type: 'message', role: 'assistant', content: [{ type: 'output_text', text: content, annotations: [] }] }],
              usage: { input_tokens: 90, output_tokens: 8, total_tokens: 98 } }.to_json
    )
  end

  it 'suggests a priority with the account key and records the usage' do
    stub_answer('{"priority":"high"}')

    expect(classifier.priority).to eq(priority: 'high')
    expect(a_request(:post, endpoint).with(headers: { 'Authorization' => 'Bearer fixture-provider-key' }) do |request|
      expect(request.body).to include('Fui cobrado duas vezes')
    end).to have_been_made.once
    expect(CrmAiUsage.sole).to have_attributes(account_id: account.id, feature: 'conversation_classifier', status: 'ok', input_tokens: 90)
  end

  it 'reads the answer inside extra text and drops an unknown priority' do
    stub_answer("```json\n{\"priority\":\"critical\"}\n```")

    expect(classifier.priority).to eq(priority: nil)
  end

  it 'suggests only labels of the account that the conversation does not have yet' do
    create(:label, account: account, title: 'aplicada')
    conversation.update!(label_list: ['aplicada'])
    create(:label, account: account, title: 'cobranca', description: 'Pagamentos e faturas')
    create(:label, account: account, title: 'entrega')
    stub_answer('{"labels":[1,9,"entrega"]}')

    expect(classifier.labels).to eq([{ title: 'cobranca' }])
    expect(a_request(:post, endpoint).with do |request|
      expect(request.body).to include('1. cobranca: Pagamentos e faturas', '2. entrega')
      expect(request.body).not_to include('aplicada')
    end).to have_been_made.once
  end

  it 'asks nothing when there is no label to suggest or no message to read' do
    expect(classifier.labels).to eq([])

    conversation.messages.destroy_all
    expect(described_class.new(conversation: conversation).priority).to eq(priority: nil)
    expect(a_request(:any, /openai/)).not_to have_been_made
  end

  it 'raises when the answer is not the expected JSON' do
    stub_answer('high')

    expect { classifier.priority }.to raise_error(described_class::Error, 'invalid_answer')
  end

  it 'raises when the provider refuses the call' do
    stub_request(:post, endpoint).to_return(status: 401, body: '{}', headers: { 'Content-Type' => 'application/json' })

    expect { classifier.priority }.to raise_error(described_class::Error, 'unauthorized')
  end

  it 'never falls back to the OpenRouter key saved before' do
    CrmAiSetting.sole.update!(openrouter_api_key: 'fixture-openrouter-key')
    CrmAiProviderKey.sole.destroy!

    expect(described_class.blocked_reason(conversation)).to eq(:provider_missing)
    expect { classifier.priority }.to raise_error(described_class::Error, 'provider_missing')
    expect(a_request(:any, /openrouter|openai/)).not_to have_been_made
  end
end
