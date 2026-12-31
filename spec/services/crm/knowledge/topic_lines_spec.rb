# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Knowledge::TopicLines do
  it 'numbers the lines and gives back the text of the file, word for word' do
    lines = described_class.new("Trocas\n\nAté 30 dias com a nota.\nFrete grátis.\n")

    expect(lines.size).to eq(4)
    expect(lines.numbered(2, 4)).to eq("3| Até 30 dias com a nota.\n4| Frete grátis.")
    expect(lines.pieces(0, 4, 4_000)).to eq(["Trocas\n\nAté 30 dias com a nota.\nFrete grátis."])
  end

  it 'breaks a very long line between words and splits a long topic without losing anything' do
    text = 'palavra ' * 1_000
    lines = described_class.new(text)

    expect(lines.size).to be > 10
    pieces = lines.pieces(0, lines.size, 4_000)
    expect(pieces.map(&:length).max).to be <= 4_000
    expect(pieces.join(' ').split).to eq(text.split)
  end

  it 'ends each window at a line, always moving forward' do
    stub_const("#{described_class}::WINDOW", 100)
    lines = described_class.new("#{'a' * 60}\n" * 5)

    expect(lines.window_end(0)).to eq(1)
    expect(lines.window_end(4)).to eq(5)
  end

  it 'leaves out the lines that only draw a rule on the page' do
    lines = described_class.new("#{"\u2015" * 37}\n________________\n- - -\nTrocas\n- até 30 dias\n")

    expect(lines.pieces(0, lines.size, 4_000)).to eq(["Trocas\n- até 30 dias"])
  end

  it 'repeats the column titles of a spreadsheet in a piece that starts after them' do
    lines = described_class.new("Planilha: Preços\nProduto | Preço\nCaneca | 10\nCamiseta | 50\n\n", table: true)

    expect(lines.pieces(3, 5, 4_000)).to eq(["Planilha: Preços\nProduto | Preço\nCamiseta | 50"])
  end
end
