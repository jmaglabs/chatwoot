require 'rails_helper'

RSpec.describe Crm::AiAgents::PendingQuestion do
  def handoff(reason: 'requested_by_ai', summary: nil, pending_question: nil)
    CrmAiHandoff.new(reason: reason, summary: summary, pending_question: pending_question)
  end

  describe '.clean' do
    it 'keeps one short line, cut with an ellipsis' do
      line = described_class.clean("Quais são\n os benefícios? #{'muito ' * 40}")

      expect(line.length).to be <= 140
      expect(line).to start_with('Quais são os benefícios? muito')
      expect(line).to end_with('…')
      expect(described_class.clean('   ')).to be_nil
    end

    it 'masks e-mails and long numbers, but keeps short ones' do
      line = described_class.clean('Mandar para ana.souza@exemplo.com ou (11) 98888-7777? CPF 123.456.789-00, plano de 2 anos')

      expect(line).to eq('Mandar para *** ou ***? CPF ***, plano de 2 anos')
    end
  end

  describe '.for_handoff' do
    it 'prefers the line the AI wrote' do
      item = handoff(summary: 'Cliente pediu algo.', pending_question: 'Quais são os benefícios da filiação?')

      expect(described_class.for_handoff(item)).to eq('Quais são os benefícios da filiação?')
    end

    it 'falls back to the first question of the summary, else its first sentence' do
      with_question = handoff(summary: 'Associado antigo, mora longe. Quais são os benefícios da filiação? Já leu o site.')
      without = handoff(reason: 'customer_asked', summary: 'Quer falar com uma pessoa. Insistiu duas vezes.')

      expect(described_class.for_handoff(with_question)).to eq('Quais são os benefícios da filiação?')
      expect(described_class.for_handoff(without)).to eq('Quer falar com uma pessoa.')
    end

    it 'shows nothing for summaries that are codes or fixed texts' do
      promised = I18n.t('crm_ai_agents.handoff.promised_summary', locale: :pt_BR)

      expect(described_class.for_handoff(handoff(reason: 'ai_unavailable', summary: 'empty_reply'))).to be_nil
      expect(described_class.for_handoff(handoff(reason: 'reply_limit'))).to be_nil
      expect(described_class.for_handoff(handoff(summary: promised))).to be_nil
      expect(described_class.for_handoff(handoff(summary: ''))).to be_nil
    end
  end

  it 'uses the short title of a case without its own line' do
    expect(described_class.for_case(SupportCase.new(title: 'Prazo de entrega'))).to eq('Prazo de entrega')
    expect(described_class.for_case(SupportCase.new(title: 'Entrega', pending_question: 'Chega até sexta?'))).to eq('Chega até sexta?')
  end
end
