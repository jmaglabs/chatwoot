require 'rails_helper'

RSpec.describe Crm::Outbound::BubbleSplitter do
  def split(text, limit)
    described_class.call(text, limit)
  end

  it 'keeps the whole text in one bubble without a limit' do
    text = "Primeiro parágrafo.\n\nSegundo parágrafo bem maior que oitenta caracteres para garantir que não quebra nada."

    expect(split(text, nil)).to eq([text])
  end

  it 'keeps short text in one bubble and strips it' do
    expect(split("  Oi, tudo bem?  \n", 80)).to eq(['Oi, tudo bem?'])
  end

  it 'returns nothing for blank text' do
    expect(split(" \n ", 80)).to eq([])
    expect(split(nil, 80)).to eq([])
  end

  it 'splits by paragraph first and packs small paragraphs together' do
    first = 'a' * 40
    second = 'b' * 30
    third = 'c' * 70
    text = "#{first}\n\n#{second}\n\n#{third}"

    expect(split(text, 80)).to eq(["#{first}\n\n#{second}", third])
  end

  it 'splits a long paragraph by sentence' do
    sentences = ['Primeira frase com algum texto aqui dentro.', 'Segunda frase também comprida o bastante!', 'Terceira?']
    bubbles = split(sentences.join(' '), 80)

    expect(bubbles).to eq([sentences[0], "#{sentences[1]} #{sentences[2]}"])
    expect(bubbles).to all(satisfy { |bubble| bubble.length <= 80 })
  end

  it 'splits a long sentence by word without cutting any word' do
    words = Array.new(40) { |index| "palavra#{index}" }
    bubbles = split(words.join(' '), 80)

    expect(bubbles.size).to be > 1
    expect(bubbles).to all(satisfy { |bubble| bubble.length <= 80 })
    expect(bubbles.join(' ').split).to eq(words)
  end

  it 'never cuts a URL longer than the limit' do
    url = "https://exemplo.com.br/#{'caminho/' * 15}pagina?x=1"
    text = "Veja o link: #{url} e me diga o que achou da proposta enviada ontem."

    bubbles = split(text, 80)

    expect(bubbles).to include(url)
    expect(bubbles.join(' ').split).to eq(text.split)
  end

  it 'does not break a sentence at the dots inside a URL' do
    text = "#{'Olá! ' * 10}Acesse https://loja.exemplo.com/a.b.c/produto.html para ver os detalhes completos agora."

    bubbles = split(text, 90)

    expect(bubbles.last).to include('https://loja.exemplo.com/a.b.c/produto.html')
  end

  it 'splits by line before sentences and keeps line breaks inside a bubble' do
    lines = ['- item um com bastante texto', '- item dois com bastante texto', '- item três com bastante texto']

    expect(split(lines.join("\n"), 70)).to eq(["#{lines[0]}\n#{lines[1]}", lines[2]])
  end

  it 'handles Windows line breaks' do
    text = "#{'a' * 50}\r\n\r\n#{'b' * 50}"

    expect(split(text, 80)).to eq(['a' * 50, 'b' * 50])
  end

  it 'counts bytes for the channels that do' do
    text = 'ação ação ação'

    expect(described_class.call(text, nil, max_bytes: 13)).to eq(['ação ação', 'ação'])
    expect(described_class.call(text, 5, max_bytes: 100)).to eq(%w[ação ação ação])
  end
end
