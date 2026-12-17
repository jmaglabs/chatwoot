require 'rails_helper'

RSpec.describe Crm::LeadSources::CustomValue do
  def cast(type, raw, options: [])
    described_class.cast({ 'type' => type, 'options' => options }, raw)
  end

  it 'reads numbers written in Brazilian and plain formats' do
    expect(cast('number', '1500')).to eq(1500)
    expect(cast('number', '1.500')).to eq(1500)
    expect(cast('number', '1.500,50')).to eq(1500.5)
    expect(cast('number', '1,5')).to eq(1.5)
    expect(cast('number', '1.5')).to eq(1.5)
    expect(cast('number', 42)).to eq(42)
    expect(cast('number', 'muitos')).to be_nil
  end

  it 'reads dates as dd/mm/yyyy or ISO and saves them as ISO' do
    expect(cast('date', '31/12/2026')).to eq('2026-12-31')
    expect(cast('date', '2026-12-31T10:00:00Z')).to eq('2026-12-31')
    expect(cast('date', '31/02/2026')).to be_nil
    expect(cast('date', 'amanhã')).to be_nil
  end

  it 'accepts only the list options, without case' do
    expect(cast('list', 'anual', options: %w[Mensal Anual])).to eq('Anual')
    expect(cast('list', 'Semanal', options: %w[Mensal Anual])).to be_nil
  end

  it 'reads checkboxes from forms and JSON, the last value winning' do
    expect(cast('checkbox', 'on')).to be(true)
    expect(cast('checkbox', 'sim')).to be(true)
    expect(cast('checkbox', false)).to be(false)
    expect(cast('checkbox', %w[false true])).to be(true)
    expect(cast('checkbox', 'talvez')).to be_nil
  end

  it 'keeps text on one line, up to 500 characters, and refuses nested values' do
    expect(cast('text', "  Acme\n Ltda ")).to eq('Acme Ltda')
    expect(cast('text', 'a' * 600).length).to eq(500)
    expect(cast('text', { 'a' => 1 })).to be_nil
  end
end
