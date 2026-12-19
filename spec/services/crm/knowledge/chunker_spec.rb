# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Knowledge::Chunker do
  it 'never loses text and keeps every piece within the size' do
    paragraphs = Array.new(40) { |n| "Título #{n}\n\n#{"Frase número #{n} do parágrafo. " * 12}\n\n" }
    text = "#{paragraphs.join}#{'x' * 3_000}\n#{'palavra ' * 600}"

    pieces = described_class.new(text).chunks.pluck(:content)

    expect(pieces.join).to eq(text)
    expect(pieces.map(&:length).max).to be <= described_class::SIZE
  end

  it 'keeps a title together with what follows it' do
    text = "#{'Texto sobre entrega. ' * 30}\n\nTrocas e devoluções\n\n#{'Texto sobre trocas. ' * 30}"

    pieces = described_class.new(text).chunks.pluck(:content)

    expect(pieces.last.lstrip).to start_with('Trocas e devoluções')
  end

  it 'repeats the sheet name and the column titles in every piece of a spreadsheet' do
    rows = Array.new(80) { |n| "Produto #{n} | #{n},90 | azul" }
    text = "Aba: Preços\nTabela de dezembro\nNome | Preço | Cor\n#{rows.join("\n")}\n\nAba: Lojas\nCidade | Telefone\nNatal | 0000"

    pieces = described_class.new(text, table: true).chunks

    expect(pieces.pluck(:content).join).to eq(text)
    expect(pieces.first[:heading]).to be_nil
    expect(pieces.second[:heading]).to eq("Aba: Preços\nTabela de dezembro\nNome | Preço | Cor")
    expect(pieces.last).to eq(heading: nil, content: "Aba: Lojas\nCidade | Telefone\nNatal | 0000")
  end
end
