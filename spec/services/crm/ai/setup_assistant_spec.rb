require 'rails_helper'

RSpec.describe Crm::Ai::SetupAssistant do
  let(:account) { create(:account) }
  let(:client) { instance_double(Crm::Ai::Client) }
  let(:interview) do
    [{ role: 'assistant', content: 'O que a empresa faz?' }, { role: 'user', content: 'Padaria, abre das 7h às 19h.' }]
  end

  include_context 'with CRM AI account key encryption'

  def answer(content)
    Crm::Ai::Result.success(content: content, usage: nil)
  end

  def stub_client
    allow(Crm::Ai::Client).to receive(:new).and_return(client)
  end

  describe '.providers' do
    it 'lists the providers with a key, cheapest first' do
      create(:crm_ai_provider_key, account: account, provider: 'openai')
      create(:crm_ai_provider_key, account: account, provider: 'gemini')

      expect(described_class.providers(account)).to eq(%w[gemini openai])
    end
  end

  describe 'the provider and model' do
    before do
      create(:crm_ai_provider_key, account: account, provider: 'openai')
      create(:crm_ai_provider_key, account: account, provider: 'anthropic')
    end

    it 'uses the chosen provider with its cheapest model' do
      assistant = described_class.new(account, provider: 'openai')

      expect([assistant.provider_slug, assistant.model]).to eq(%w[openai] + [Crm::Ai::AccountProvider.default_model_for('openai')])
    end

    it 'falls back to the cheapest provider with a key' do
      assistant = described_class.new(account, provider: 'gemini')

      expect([assistant.provider_slug, assistant.model]).to eq(%w[anthropic claude-haiku-4-5])
    end

    it 'calls through the AI client with that provider and its own feature' do
      stub_client
      allow(client).to receive(:chat).and_return(answer('{"reply":"E o endereço?","ready":false}'))

      described_class.new(account, provider: 'anthropic').reply(interview)

      expect(Crm::Ai::Client).to have_received(:new) do |**args|
        expect(args).to include(account: account, feature: 'setup_assistant')
        expect(args[:provider]).to have_attributes(provider: 'anthropic', model: 'claude-haiku-4-5')
      end
    end
  end

  describe '#reply' do
    let(:assistant) { described_class.new(account) }

    before { stub_client }

    it 'gives the next question and whether the proposal can be built' do
      allow(client).to receive(:chat).and_return(answer('{"reply":"Qual o endereço?","ready":false}'))

      outcome = assistant.reply(interview)

      expect(outcome).to be_ok
      expect(outcome.data).to eq(reply: 'Qual o endereço?', ready: false)
      expect(client).to have_received(:chat) do |**args|
        expect(args[:messages].last).to eq(role: 'user', content: 'Padaria, abre das 7h às 19h.')
        expect(args[:system]).to include('Never ask for passwords, API keys')
      end
    end

    it 'keeps a plain text answer as the question' do
      allow(client).to receive(:chat).and_return(answer('Qual o endereço?'))

      expect(assistant.reply(interview).data).to eq(reply: 'Qual o endereço?', ready: false)
    end

    it 'says ready when the model does' do
      allow(client).to receive(:chat).and_return(answer('{"reply":"Pronto para montar.","ready":true}'))

      expect(assistant.reply(interview).data[:ready]).to be(true)
    end

    it 'gives the reason of a blocked call' do
      allow(client).to receive(:chat).and_return(Crm::Ai::Result.blocked(:over_budget, usage: nil))

      outcome = assistant.reply(interview)

      expect(outcome).not_to be_ok
      expect(outcome.reason).to eq('over_budget')
    end

    it 'refuses an interview that does not end with the administrator' do
      expect { assistant.reply([{ role: 'assistant', content: 'Oi' }]) }.to raise_error(described_class::InvalidMessages)
      expect { assistant.reply([{ role: 'system', content: 'Oi' }]) }.to raise_error(described_class::InvalidMessages)
    end

    it 'refuses an interview with too many answers' do
      long = Array.new(described_class::MAX_TURNS + 1) { { role: 'user', content: 'resposta' } }

      expect { assistant.reply(long) }.to raise_error(described_class::InvalidMessages)
    end
  end

  describe '#propose' do
    let(:assistant) { described_class.new(account) }
    let(:proposal) do
      {
        facts: ['Abre das 7h às 19h.', '', 'Abre das 7h às 19h.', 'x' * 400],
        articles: [{ title: 'Preços', content: 'Pão francês: R$ 1,00' }, { title: '', content: 'sem título' }, 'texto'],
        agent: { name: '', instructions: 'Você atende a padaria.', handoff_message: 'Vou chamar alguém.' }
      }.to_json
    end

    before { stub_client }

    it 'cleans the proposal to what can be saved' do
      allow(client).to receive(:chat).and_return(answer("Aqui está:\n#{proposal}"))

      data = assistant.propose(interview).data

      expect(data[:facts]).to eq(['Abre das 7h às 19h.', 'x' * CrmCompanyMemory::MAX_CONTENT])
      expect(data[:articles]).to eq([{ title: 'Preços', content: 'Pão francês: R$ 1,00' }])
      expect(data[:agent]).to eq(name: 'Customer service', instructions: 'Você atende a padaria.', handoff_message: 'Vou chamar alguém.')
    end

    it 'sends the interview as one transcript and asks not to invent' do
      allow(client).to receive(:chat).and_return(answer(proposal))

      assistant.propose(interview)

      expect(client).to have_received(:chat) do |**args|
        expect(args[:messages].first[:content]).to include('Administrator: Padaria, abre das 7h às 19h.', 'Assistant: O que a empresa faz?')
        expect(args[:system]).to include('never invent prices')
      end
    end

    it 'may follow the last question, but needs an answer' do
      allow(client).to receive(:chat).and_return(answer(proposal))
      asked = interview + [{ role: 'assistant', content: 'Algo mais?' }]

      expect(assistant.propose(asked)).to be_ok
      expect { assistant.propose(interview.first(1)) }.to raise_error(described_class::InvalidMessages)
    end

    it 'says the answer was not usable' do
      allow(client).to receive(:chat).and_return(answer('Não consegui.'))

      expect(assistant.propose(interview).reason).to eq('invalid_answer')
    end
  end
end
