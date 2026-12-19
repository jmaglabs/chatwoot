require 'rails_helper'

RSpec.describe Crm::AiAgents::RouterClassifier do
  let(:account) { create(:account) }
  let(:agent) { create(:crm_ai_agent, account: account) }
  let(:router) { create(:crm_ai_router, agent: agent, context_messages: 1) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:history) do
    [{ role: 'user', content: 'Oi' }, { role: 'assistant', content: 'Olá, tudo bem?' }, { role: 'user', content: "Quero\na segunda via" }]
  end

  before { allow(Crm::Ai::Client).to receive(:new).and_return(client) }

  def answer(content)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: content, usage: nil))
    described_class.new(router).call(history)
  end

  it 'reads the intent and how sure the model is, also between other words' do
    expect(answer('{"intent": 1, "confidence": 0.85}')).to have_attributes(intent: router.intents.first, confidence: 85, error: nil)
    expect(answer("```json\n{\"intent\": \"1\", \"confidence\": 92}\n```")).to have_attributes(intent: router.intents.first, confidence: 92)
    expect(answer('{"intent": 0, "confidence": 0.9}')).to have_attributes(intent: nil, confidence: 90, error: nil)
  end

  it 'never raises because of what the model wrote' do
    ['', 'Financeiro', '{"intent": 2, "confidence": 1}', '{"intent": 1}', '{"intent": 1, "confidence": -1}', '{intent: 1}', '[1]'].each do |content|
      expect(answer(content)).to have_attributes(intent: nil, confidence: nil, error: 'invalid_answer')
    end
  end

  it 'says why there was no answer' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:over_budget, usage: nil))

    expect(described_class.new(router).call(history)).to have_attributes(intent: nil, error: 'over_budget')
  end

  it 'sends the subjects and only the chosen number of previous messages, with the provider of the router' do
    router.intents.first.update!(examples: ['Cadê meu boleto?'])
    answer('{"intent": 1, "confidence": 1}')

    expect(Crm::Ai::Client).to have_received(:new).with(hash_including(feature: 'router', source: router, agent: router))
    expect(client).to have_received(:chat).with(hash_including(
                                                  system: a_string_including('1. Financeiro: Boletos e pagamentos', '"Cadê meu boleto?"'),
                                                  prompt: "Messages before it, oldest first:\ncompany: \"Olá, tudo bem?\"\n\n" \
                                                          "Last customer message:\n\"Quero\\na segunda via\""
                                                ))
  end

  it 'sends no previous message when the router uses none' do
    router.update!(context_messages: 0)
    answer('{"intent": 1, "confidence": 1}')

    expect(client).to have_received(:chat).with(hash_including(prompt: "Last customer message:\n\"Quero\\na segunda via\""))
  end
end
