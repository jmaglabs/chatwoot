require 'rails_helper'

RSpec.describe Crm::Followups::KeywordClassifier do
  let(:categories) do
    [
      { 'key' => 'yes', 'label' => 'Quer', 'keywords' => ['sim', 'quero', 'pode ser'] },
      { 'key' => 'no', 'label' => 'Não quer', 'keywords' => ['não', 'nao quero'] },
      { 'key' => 'price', 'label' => 'Preço', 'keywords' => ['preço'] }
    ]
  end

  it 'ignores case and accents' do
    expect(described_class.classify('PRECO?', categories)).to eq('price')
    expect(described_class.classify('Pode Sêr', categories)).to eq('yes')
  end

  it 'matches whole words only' do
    expect(described_class.classify('assim não dá', categories)).to eq('no')
    expect(described_class.classify('assimetria', categories)).to be_nil
  end

  it 'prefers the longest keyword and then the first category' do
    expect(described_class.classify('Não quero mais', categories)).to eq('no')
    expect(described_class.classify('sim ou não', categories)).to eq('yes')
  end

  it 'returns nil for empty text' do
    expect(described_class.classify(nil, categories)).to be_nil
  end
end
