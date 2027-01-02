require 'rails_helper'

RSpec.describe Integrations::WeatherForecast::Geocoder do
  let(:nominatim) { %r{\Ahttps://nominatim\.openstreetmap\.org/search\?} }
  let(:results) do
    [
      { 'lat' => '-22.9110137', 'lon' => '-43.2093727', 'name' => 'Rio de Janeiro',
        'address' => { 'city' => 'Rio de Janeiro', 'state' => 'Rio de Janeiro', 'country' => 'Brasil', 'country_code' => 'br' } },
      { 'lat' => '-22.5050', 'lon' => '-43.1786', 'name' => 'Petrópolis',
        'address' => { 'town' => 'Petrópolis', 'state' => 'Rio de Janeiro', 'country' => 'Brasil', 'country_code' => 'br' } },
      { 'lat' => 'x', 'lon' => '1', 'name' => 'Inválido', 'address' => {} }
    ]
  end

  before { clear_weather_forecast_cache }
  after { clear_weather_forecast_cache }

  it 'searches settlements with an identifying User-Agent and returns name, place, coordinates and zone' do
    stub = stub_request(:get, nominatim)
           .with(query: hash_including('q' => 'Rio de Janeiro', 'format' => 'jsonv2', 'featureType' => 'settlement'),
                 headers: { 'User-Agent' => 'JMAGLabsChatwoot/1.0 github.com/jmaglabs/chatwoot' })
           .to_return(status: 200, body: results.to_json, headers: { 'Content-Type' => 'application/json' })

    found = described_class.search('  Rio   de Janeiro ')

    expect(stub).to have_been_requested.once
    expect(found.size).to eq(2)
    expect(found.first).to include('name' => 'Rio de Janeiro', 'region' => 'Rio de Janeiro', 'country' => 'Brasil',
                                   'country_code' => 'BR', 'latitude' => -22.911, 'longitude' => -43.2094,
                                   'timezone' => 'America/Sao_Paulo')
    expect(found.first['timezones']).to include('America/Sao_Paulo')
    expect(found.second['name']).to eq('Petrópolis')
  end

  it 'keeps the answer for the same search' do
    stub = stub_request(:get, nominatim).to_return(status: 200, body: results.to_json)

    described_class.search('Petrópolis')
    Redis::Alfred.delete(described_class::THROTTLE_KEY)
    described_class.search('petrópolis')
    expect(stub).to have_been_requested.once
  end

  it 'does not search with less than 2 letters' do
    expect(described_class.search('a')).to eq([])
    expect(described_class.new(' ').valid_query?).to be(false)
  end

  it 'refuses a second search in the same second' do
    stub_request(:get, nominatim).to_return(status: 200, body: '[]')
    allow_any_instance_of(described_class).to receive(:sleep) # rubocop:disable RSpec/AnyInstance
    Redis::Alfred.set(described_class::THROTTLE_KEY, '1', ex: 5)

    expect { described_class.search('Curitiba') }.to raise_error(Integrations::WeatherForecast::BusyError)
  end

  it 'turns errors of the service into UnavailableError' do
    stub_request(:get, nominatim).to_return(status: 503, body: 'busy')
    expect { described_class.search('Curitiba') }.to raise_error(Integrations::WeatherForecast::UnavailableError)

    Redis::Alfred.delete(described_class::THROTTLE_KEY)
    stub_request(:get, nominatim).to_timeout
    expect { described_class.search('Niterói') }.to raise_error(Integrations::WeatherForecast::UnavailableError)
  end
end
