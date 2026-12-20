require 'rails_helper'

RSpec.describe Crm::AiAgents::PromiseCheck do
  describe '.promised?' do
    [
      'Vou conectá-lo com um de nossos atendentes… Um momento.',
      'Entendi! Vou te transferir para a nossa equipe.',
      'Já estou passando você para um especialista.',
      'Um atendente vai falar com você em instantes.',
      'Certo, a equipe já vai te responder por aqui.',
      'Ótima pergunta! Vou verificar e já te retorno.',
      'Deixa eu verificar isso para você.',
      'Vou verificar isso para você! 😊',
      'Perfeito, só um momento, por favor.',
      'Aguarde um instante.',
      'Volto em breve com a resposta.',
      "I'll connect you with one of our agents.",
      'Let me check that for you. One moment.'
    ].each do |text|
      it "catches #{text.inspect}" do
        expect(described_class.promised?(text)).to be(true)
      end
    end

    [
      'Abrimos das 9h às 18h, de segunda a sexta.',
      'O boleto leva um minuto para aparecer no app. Aguarde o boleto chegar no seu e-mail.',
      'Vou verificar: o seu pedido 123 já saiu e chega amanhã. Posso ajudar em algo mais?',
      'Nosso time de vendas atende das 9h às 18h.',
      'Você recebe o aviso por e-mail assim que o pagamento cair.',
      'Já passamos o seu pedido para o setor de entregas.',
      'Depois do pagamento, a equipe entra em contato em até 2 dias úteis.',
      'Os benefícios da filiação são desconto em consultas e assistência jurídica.',
      ''
    ].each do |text|
      it "lets #{text.inspect} through" do
        expect(described_class.promised?(text)).to be(false)
      end
    end

    it 'does not count a promise made together with the tool that does it' do
      text = 'Vou verificar com a equipe e já te retorno.'

      expect(described_class.promised?(text, [{ name: 'open_case' }])).to be(false)
      expect(described_class.promised?(text, [{ name: 'handoff' }])).to be(false)
      expect(described_class.promised?(text, [{ name: 'add_label' }])).to be(true)
    end
  end
end
