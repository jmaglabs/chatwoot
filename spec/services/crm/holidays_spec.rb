require 'rails_helper'

RSpec.describe Crm::Holidays do
  it 'computes Easter' do
    expect(described_class.easter(2026)).to eq(Date.new(2026, 4, 5))
    expect(described_class.easter(2027)).to eq(Date.new(2027, 3, 28))
  end

  it 'knows the fixed and the movable national holidays' do
    expect(described_class.name(Date.new(2026, 12, 25))).to be_present
    expect(described_class.holiday?(Date.new(2026, 4, 3))).to be(true) # Sexta-feira Santa
    expect(described_class.holiday?(Date.new(2026, 2, 17))).to be(true) # Carnaval
    expect(described_class.holiday?(Date.new(2026, 6, 4))).to be(true) # Corpus Christi
    expect(described_class.holiday?(Date.new(2026, 12, 18))).to be(false)
  end

  it 'has the Black Consciousness Day only from 2024' do
    expect(described_class.holiday?(Date.new(2023, 11, 20))).to be(false)
    expect(described_class.holiday?(Date.new(2026, 11, 20))).to be(true)
  end
end
