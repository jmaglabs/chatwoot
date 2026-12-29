# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Crm::Ai::PdfFile, :knowledge_files do
  def code
    yield
    nil
  rescue Crm::Ai::MediaError => e
    e.code
  end

  it 'reads the text, and only the beginning of a long one' do
    expect(described_class.new(pdf_bytes('Pedido 1234 de Ana.', 'Entrega na sexta-feira.')).content)
      .to include('text' => a_string_including('Pedido 1234 de Ana.', 'Entrega na sexta-feira.'), 'pages' => 2, 'cut' => false)

    long = described_class.new(pdf_bytes("Item de pedido com nome comprido.\n" * 500)).content
    expect(long).to include('cut' => true)
    expect(long['text'].length).to eq(described_class::MAX_CHARS)
  end

  it 'gives the first pages of a scan as pictures' do
    pdf = described_class.new(pdf_bytes(:image, :image, :image))

    expect(pdf.content).to eq('scan' => true)
    expect(pdf.pictures(2)).to contain_exactly(be_a(Crm::Ai::Photo), be_a(Crm::Ai::Photo))
  end

  it 'refuses what it cannot open' do
    locked = pdf_bytes('Extrato') { |pdf| pdf.encrypt_document(user_password: 'x', owner_password: 'y') }

    expect(code { described_class.new('') }).to eq('pdf_unreadable')
    expect(code { described_class.new('texto') }).to eq('pdf_unreadable')
    expect(code { described_class.new("%PDF-#{'0' * described_class::MAX_BYTES}") }).to eq('pdf_too_big')
    expect(code { described_class.new(locked).content }).to eq('pdf_password')
    expect(code { described_class.new('%PDF-1.4 broken').pictures(5) }).to eq('pdf_unreadable')
  end

  it 'says the PDF cannot be opened when the server has no program for the pages' do
    allow(Process).to receive(:spawn).and_raise(Errno::ENOENT)

    expect(code { described_class.new(pdf_bytes(:image)).pictures(5) }).to eq('pdf_unreadable')
  end

  it 'opens the pages without our secrets and with limits' do
    allow(Process).to receive(:spawn).and_call_original

    described_class.new(pdf_bytes(:image)).pictures(1)

    expect(Process).to have_received(:spawn) do |env, *, **options|
      expect(env.keys - Crm::Knowledge::LimitedProcess::ENV_KEYS).to eq(['LANG'])
      expect(options).to include(unsetenv_others: true, rlimit_as: 1.gigabyte, rlimit_cpu: 30)
    end
  end
end
