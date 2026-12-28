require 'rails_helper'

RSpec.describe Crm::AiAgents::RobotGuard do
  let(:start) { Time.utc(2026, 12, 28, 12, 0, 0) }
  let(:menu) { 'Olá! Digite 1 para Vendas, 2 para Suporte ou 3 para Financeiro.' }

  # rounds: [what the contact wrote, or several texts in a row; seconds after our message].
  # Our own answer comes a minute after each one.
  def signal(rounds, ours_first: true)
    at = start
    entries = ours_first ? [{ role: 'assistant', text: 'Oi!', at: at }] : []
    rounds.each do |texts, seconds|
      at += seconds
      Array(texts).each_with_index { |text, index| entries << { role: 'user', text: text, at: at + index } }
      at += 60
      entries << { role: 'assistant', text: 'Certo.', at: at }
    end
    described_class.new(entries[..-2]).signal
  end

  describe 'the same message again and again' do
    it 'is a robot at the 4th time when it comes at once' do
      expect(signal([[menu, 3]] * 3)).to be_nil
      expect(signal([[menu, 3]] * 4)).to have_attributes(kind: :repeated, times: 4)
    end

    it 'counts the first one also when it opened the conversation' do
      expect(signal([[menu, 0]] + ([[menu, 4]] * 3), ours_first: false)).to have_attributes(kind: :repeated, times: 4)
    end

    it 'is a robot only at the 6th time when it takes longer' do
      expect(signal([[menu, 50]] * 5)).to be_nil
      expect(signal([[menu, 50]] * 6)).to have_attributes(kind: :repeated, times: 6)
    end

    it 'sees through a detail that changes, capitals, accents and other messages in between' do
      away = 'Olá! No momento não estamos disponíveis, responderemos assim que possível. Seu protocolo de atendimento é o'
      expect(signal(Array.new(4) { |index| ["#{away} #{1000 + index}.", 3] })).to have_attributes(kind: :repeated)
      expect(signal([[menu, 3], [menu.upcase, 3], ['Opção inválida.', 3], [menu.tr('á', 'a'), 3], [[menu, 'Aguarde'], 3]]))
        .to have_attributes(kind: :repeated, times: 4)
    end

    it 'accepts who asks the same about one order after another, at the pace of a person' do
      question = 'Oi, preciso da segunda via do boleto e da previsão de entrega do pedido número'
      expect(signal(Array.new(12) { |index| ["#{question} #{1001 + index}", 45] })).to be_nil
    end

    it 'counts a message sent many times in a row, without our answer, only once' do
      expect(signal([[[menu] * 10, 3], [[menu] * 10, 3]])).to be_nil
    end
  end

  describe 'answers nobody could type' do
    def fast(rounds, seconds: 3)
      # Another text each time: only the speed tells.
      words = %w[boleto entrega frete garantia troca prazo horário endereço cadastro contrato]
      words.first(rounds).map { |word| ["Sobre #{word} #{word.reverse}, recebemos a sua solicitação e vamos responder #{word * 2}", seconds] }
    end

    it 'is a robot after 8 rounds in a row' do
      expect(signal(fast(7))).to be_nil
      expect(signal(fast(8))).to have_attributes(kind: :too_fast, times: 8)
    end

    it 'starts to count again when one answer takes the time of a person' do
      expect(signal(fast(5) + fast(1, seconds: 40) + fast(5))).to be_nil
    end
  end

  describe 'people' do
    it 'never minds how many messages there were' do
      rounds = Array.new(300) { |index| ["Mais uma dúvida, agora sobre o item #{index} do catálogo #{index * 7}", 45] }
      expect(signal(rounds)).to be_nil
    end

    it 'accepts "ok", "sim" and greetings as many times as they come, at any speed' do
      expect(signal(([['ok', 2], ['sim', 1], ['Bom dia!', 2], ['👍', 1], ['Isso mesmo, obrigado', 2]] * 10))).to be_nil
    end

    it 'accepts a question asked again because it was not answered' do
      expect(signal([['Qual é o valor da mensalidade do plano família?', 20]] * 4)).to be_nil
    end

    it 'accepts who writes many short messages and types fast' do
      expect(signal([[['oi', 'tudo bem', 'queria saber do frete', 'pra Curitiba'], 4]] * 12)).to be_nil
      # 39 characters in 6 seconds, round after round.
      expect(signal(Array.new(12) { |index| ["quero #{index} caixas e o prazo de entrega ai", 6] })).to be_nil
    end

    it 'accepts one welcome and one away message of WhatsApp Business' do
      welcome = 'Olá! Agradecemos seu contato com a Padaria Teste. Como podemos ajudar?'
      away = 'No momento não estamos disponíveis, mas responderemos assim que possível.'
      expect(signal([[[welcome, away], 1], ['Oi, sou o dono, pode falar', 60], ['Quero fazer um pedido', 30]])).to be_nil
    end

    it 'forgets what is older than two hours' do
      expect(signal([[menu, 3.hours.to_i]] * 8)).to be_nil
    end

    it 'has nothing to say without texts' do
      expect(described_class.new([]).signal).to be_nil
      expect(signal([[nil, 2]] * 10)).to be_nil
      expect(described_class.new([{ role: 'assistant', text: menu, at: start }]).signal).to be_nil
    end
  end

  it 'reads only the repetition when there are no times, as in the test screen' do
    entries = Array.new(5) { [{ role: 'user', text: menu }, { role: 'assistant', text: 'Vendas' }] }.flatten
    expect(described_class.new(entries).signal).to be_nil
    expect(described_class.new(entries + [{ role: 'user', text: menu }]).signal).to have_attributes(kind: :repeated, times: 6)
  end

  it 'tells the team what it saw, in the language of the account' do
    expect(described_class::Signal.new(:repeated, 4).summary(create(:account, locale: 'pt_BR'))).to include('mesma mensagem', '4 vezes')
    expect(described_class::Signal.new(:too_fast, 8).summary(create(:account, locale: 'en'))).to include('8 times in a row')
  end
end
