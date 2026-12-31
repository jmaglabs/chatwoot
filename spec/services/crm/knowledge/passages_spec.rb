# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Knowledge::Passages do
  let(:item_class) { Struct.new(:id, :title, :content) }
  let(:words_of) { ->(text) { text.downcase.scan(/[[:alnum:]]+/).to_set } }

  def question(number, about)
    "Pergunta: como funciona #{about} #{number}?\nResposta: #{about} #{number} funciona assim.\n\n#{'detalhe ' * 80}fim.\n\n"
  end

  def faq(special = 'reembolso')
    (1..30).map { |n| question(n, n == 27 ? special : 'anuncio') }.join
  end

  def pick(items, query, limit: 4_000)
    described_class.pick(items, words: words_of.call(query), limit: limit, words_of: words_of)
  end

  it 'keeps each question with its answer in one passage' do
    passages = described_class.split(faq)

    expect(passages.size).to be > 5
    expect(passages.map(&:length).max).to be <= described_class::WHOLE
    expect(passages).to all(start_with('Pergunta:'))
    expect(passages.join("\n\n").split).to eq(faq.split)
  end

  # Each passage that has an answer starts with, or repeats, the question of that answer.
  def pairs(passages)
    passages.flat_map do |passage|
      lines = passage.lines.map(&:strip).reject { |line| line.empty? || line == '[...]' }
      lines.each_cons(2).filter_map { |asked, answer| [asked[/\d+\?/].to_i, answer[/\d+/].to_i] if asked.end_with?('?') && !answer.end_with?('?') }
    end
  end

  it 'keeps each unmarked question with its own answer when the answers have no full stop' do
    content = (1..120).map { |n| "Qual o valor do modelo #{n}?\nR$ #{n} no pix\n" }.join("\n")
    passages = described_class.split(content)

    expect(passages).to all(start_with('Qual o valor do modelo'))
    expect(pairs(passages)).to eq((1..120).map { |n| [n, n] })
  end

  it 'keeps each unmarked question with its own answer when there is no blank line' do
    content = (1..150).map { |n| "Qual o preço do plano #{n}?\nCusta R$ #{n} por mês.\n" }.join
    passages = described_class.split(content)

    expect(passages).to all(start_with('Qual o preço do plano'))
    expect(pairs(passages)).to eq((1..150).map { |n| [n, n] })
  end

  it 'keeps a question wrapped in two lines together' do
    content = (1..150).map { |n| "Qual é o preço do plano #{n} para quem\nassina no meio do mês?\nCusta R$ #{n}\n" }.join

    expect(described_class.split(content)).to all(match(/\AQual é o preço do plano.*R\$ \d+\z/m))
  end

  it 'does not break a sentence at a blank line in the middle of it' do
    paragraph = "A loja não administra imóveis\n\nanunciados nos classificados.\n\n"

    expect(described_class.split(paragraph * 60)).to all(start_with('A loja').and(end_with('classificados.')))
  end

  it 'repeats the question in each piece of an answer too long for one' do
    answer = "Pergunta: quais são as regras?\n#{"Uma regra da loja.\n" * 400}"
    passages = described_class.split(answer)

    expect(passages.size).to be > 3
    expect(passages).to all(start_with('Pergunta: quais são as regras?'))
    expect(passages.map(&:length).max).to be <= described_class::PASSAGE + 50
  end

  it 'takes from a long article the passage that answers, with room left for the others' do
    long = item_class.new(1, 'Dúvidas', faq)
    short = item_class.new(2, 'Horário do reembolso', 'Das 9h às 18h.')

    picked = pick([long, short], 'reembolso')

    expect(picked.map(&:id)).to contain_exactly(1, 2)
    excerpt = picked.find { |item| item.id == 1 }
    expect(excerpt.content).to include('Pergunta: como funciona reembolso 27?', 'Resposta: reembolso 27 funciona assim.')
    expect(picked.sum { |item| item.title.length + item.content.length }).to be <= 4_000
    expect(picked).to include(short)
  end

  it 'never leaves a long article out just for its size' do
    long = item_class.new(1, 'Dúvidas', faq)

    expect(pick([long], 'nada parecido').map(&:id)).to eq([1])
    expect(pick([long], 'nada parecido').first.content.length).to be_between(1_000, 4_000)
  end

  it 'gives the start of every article before the rest of a long one when nothing matches' do
    items = [item_class.new(1, 'Dúvidas', faq), item_class.new(2, 'Mais dúvidas', faq)]

    expect(pick(items, 'nada parecido').map(&:id)).to eq([1, 2])
  end

  it 'does not let the title of a long article alone take all the room' do
    long = item_class.new(1, 'Reembolso', faq('anuncio'))
    other = item_class.new(2, 'Trocas', 'O reembolso sai em 5 dias.')

    expect(pick([long, other], 'reembolso').map(&:id)).to eq([1, 2])
  end

  it 'gives a short article whole or not at all' do
    big = item_class.new(1, 'Frete', 'frete ' * 100)
    small = item_class.new(2, 'Prazo', 'Prazo de 5 dias.')

    expect(pick([big, small], 'frete', limit: 200)).to eq([small])
  end
end
