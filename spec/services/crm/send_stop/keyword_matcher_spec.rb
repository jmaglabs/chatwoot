require 'rails_helper'

RSpec.describe Crm::SendStop::KeywordMatcher do
  let(:keywords) { %w[SAIR PARAR STOP CANCELAR] }

  describe '.match' do
    it 'matches the whole message ignoring case and spaces' do
      expect(described_class.match('sair', keywords)).to eq('SAIR')
      expect(described_class.match("  Stop \n", keywords)).to eq('STOP')
    end

    it 'ignores accents on either side' do
      expect(described_class.match('PARÁR', keywords)).to eq('PARAR')
      expect(described_class.match('cancelar', %w[CANCELÁR])).to eq('CANCELÁR')
    end

    it 'ignores punctuation, symbols and emoji' do
      expect(described_class.match('Sair!!!', keywords)).to eq('SAIR')
      expect(described_class.match('"parar."', keywords)).to eq('PARAR')
      expect(described_class.match('STOP 🛑', keywords)).to eq('STOP')
      expect(described_class.match('...cancelar?', keywords)).to eq('CANCELAR')
    end

    it 'matches keywords with more than one word' do
      expect(described_class.match('não quero mais!', ['NAO QUERO MAIS'])).to eq('NAO QUERO MAIS')
    end

    it 'does not match a keyword inside a longer sentence' do
      expect(described_class.match('Quero sair do grupo', keywords)).to be_nil
      expect(described_class.match('não vou parar de comprar', keywords)).to be_nil
      expect(described_class.match('stop it', keywords)).to be_nil
      expect(described_class.match('sair sair', keywords)).to be_nil
    end

    it 'does not match words that only contain the keyword' do
      expect(described_class.match('saira', keywords)).to be_nil
      expect(described_class.match('stopped', keywords)).to be_nil
    end

    it 'ignores blank, punctuation-only and very long texts' do
      expect(described_class.match('', keywords)).to be_nil
      expect(described_class.match(nil, keywords)).to be_nil
      expect(described_class.match('!!!', keywords)).to be_nil
      expect(described_class.match("sair#{' ' * 250}", keywords)).to be_nil
    end

    it 'returns nil without keywords' do
      expect(described_class.match('sair', [])).to be_nil
      expect(described_class.match('sair', nil)).to be_nil
    end
  end

  describe '.normalize' do
    it 'lowercases, removes accents and punctuation and squeezes spaces' do
      expect(described_class.normalize("  Não,   QUERO\tmais! ")).to eq('nao quero mais')
    end
  end
end
