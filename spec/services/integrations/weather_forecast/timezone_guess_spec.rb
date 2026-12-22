require 'rails_helper'

RSpec.describe Integrations::WeatherForecast::TimezoneGuess do
  it 'picks the zone of the nearest main city of the country' do
    expect(described_class.guess(country_code: 'BR', latitude: -22.9068, longitude: -43.1729)).to eq('America/Sao_Paulo')
    expect(described_class.guess(country_code: 'br', latitude: -3.119, longitude: -60.0217)).to eq('America/Manaus')
    expect(described_class.guess(country_code: 'BR', latitude: -9.9747, longitude: -67.81)).to eq('America/Rio_Branco')
  end

  it 'uses the only zone of a country with one zone' do
    expect(described_class.guess(country_code: 'UY', latitude: -34.9, longitude: -56.16)).to eq('America/Montevideo')
  end

  it 'returns nil for an unknown country and lists the zones of a country' do
    expect(described_class.guess(country_code: 'XX', latitude: 0, longitude: 0)).to be_nil
    expect(described_class.zones_for('BR')).to include('America/Sao_Paulo', 'America/Manaus')
    expect(described_class.zones_for(nil)).to eq([])
  end

  it 'accepts only real zone identifiers' do
    expect(described_class.valid?('America/Bahia')).to be(true)
    expect(described_class.valid?('Mars/Base')).to be(false)
    expect(described_class.valid?('')).to be(false)
  end
end
