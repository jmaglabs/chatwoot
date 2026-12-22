require 'rails_helper'

RSpec.describe Integrations::WeatherForecast::Client do
  let(:url) { 'https://api.met.no/weatherapi/locationforecast/2.0/complete?lat=-22.9068&lon=-43.1729' }
  let(:start) { Time.utc(2026, 12, 22, 0, 0) }
  let(:body) { met_body(start: start).to_json }
  let(:met_headers) do
    { 'Content-Type' => 'application/json', 'Last-Modified' => 'Tue, 22 Dec 2026 00:17:36 GMT', 'Expires' => 'Tue, 22 Dec 2026 00:49:11 GMT' }
  end

  before { clear_weather_forecast_cache }
  after { clear_weather_forecast_cache }

  def fetch(lat: -22.90684, lon: -43.172898)
    described_class.fetch(latitude: lat, longitude: lon)
  end

  it 'asks MET with an identifying User-Agent and at most 4 decimals' do
    stub = stub_request(:get, url).with(headers: { 'User-Agent' => 'JMAGLabsChatwoot/1.0 github.com/jmaglabs/chatwoot' })
                                  .to_return(status: 200, body: body, headers: met_headers)

    travel_to(Time.utc(2026, 12, 22, 0, 20)) { expect(fetch.data.dig('properties', 'timeseries')).to be_present }
    expect(stub).to have_been_requested.once
  end

  it 'keeps the forecast for 3 hours outside the Nordic region, even when Expires is sooner' do
    stub = stub_request(:get, url).to_return(status: 200, body: body, headers: met_headers)

    travel_to(Time.utc(2026, 12, 22, 0, 20)) { fetch }
    travel_to(Time.utc(2026, 12, 22, 3, 0)) { fetch }
    expect(stub).to have_been_requested.once
  end

  it 'waits for Expires when it is later than the minimum interval' do
    headers = met_headers.merge('Expires' => 'Tue, 22 Dec 2026 06:00:00 GMT')
    stub = stub_request(:get, url).to_return(status: 200, body: body, headers: headers)

    travel_to(Time.utc(2026, 12, 22, 0, 20)) { fetch }
    travel_to(Time.utc(2026, 12, 22, 5, 0)) { fetch }
    expect(stub).to have_been_requested.once
  end

  it 'asks again with If-Modified-Since and keeps the stored forecast on 304' do
    stub_request(:get, url).to_return(status: 200, body: body, headers: met_headers)
    travel_to(Time.utc(2026, 12, 22, 0, 20)) { fetch }

    revalidation = stub_request(:get, url).with(headers: { 'If-Modified-Since' => 'Tue, 22 Dec 2026 00:17:36 GMT' })
                                          .to_return(status: 304, headers: { 'Expires' => 'Tue, 22 Dec 2026 04:00:00 GMT' })
    travel_to(Time.utc(2026, 12, 22, 3, 30)) do
      result = fetch
      expect(result.data.dig('properties', 'meta', 'updated_at')).to eq(start.iso8601)
    end
    expect(revalidation).to have_been_requested.once
  end

  it 'reads a gzip answer' do
    gz = StringIO.new
    Zlib::GzipWriter.wrap(gz) { |writer| writer.write(body) }
    stub_request(:get, url).to_return(status: 200, body: gz.string, headers: met_headers.merge('Content-Encoding' => 'gzip'))

    travel_to(Time.utc(2026, 12, 22, 0, 20)) { expect(fetch.data.dig('properties', 'timeseries').size).to be > 60 }
  end

  it 'uses the stored forecast when MET fails and raises without one' do
    stub_request(:get, url).to_return(status: 200, body: body, headers: met_headers).then.to_return(status: 500)
    travel_to(Time.utc(2026, 12, 22, 0, 20)) { fetch }
    travel_to(Time.utc(2026, 12, 22, 4, 0)) { expect(fetch.fetched_at).to eq(Time.utc(2026, 12, 22, 0, 20)) }

    clear_weather_forecast_cache
    stub_request(:get, url).to_timeout
    expect { fetch }.to raise_error(Integrations::WeatherForecast::UnavailableError)
  end

  it 'refuses an answer without a timeseries' do
    stub_request(:get, url).to_return(status: 200, body: { properties: {} }.to_json, headers: met_headers)
    expect { fetch }.to raise_error(Integrations::WeatherForecast::UnavailableError)
  end

  it 'uses a User-Agent set on the server' do
    allow(ENV).to receive(:fetch).and_call_original
    allow(ENV).to receive(:fetch).with('WEATHER_FORECAST_USER_AGENT', '').and_return('EmpresaExemplo/2.0 suporte@example.com')
    stub = stub_request(:get, url).with(headers: { 'User-Agent' => 'EmpresaExemplo/2.0 suporte@example.com' })
                                  .to_return(status: 200, body: body, headers: met_headers)
    fetch
    expect(stub).to have_been_requested
  end
end
