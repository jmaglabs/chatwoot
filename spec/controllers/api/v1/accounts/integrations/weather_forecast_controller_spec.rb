require 'rails_helper'

RSpec.describe 'Weather forecast integration API', type: :request do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:agent) { create(:user, account: account, role: :agent) }
  let(:path) { "/api/v1/accounts/#{account.id}/integrations/weather_forecast" }
  let(:met_url) { %r{\Ahttps://api\.met\.no/weatherapi/locationforecast/2\.0/complete\?lat=-22\.9068&lon=-43\.1729\z} }
  let(:city) do
    { name: 'Rio de Janeiro', region: 'Rio de Janeiro', country: 'Brasil', country_code: 'BR',
      latitude: -22.906847, longitude: -43.172897, timezone: 'America/Sao_Paulo' }
  end

  before { clear_weather_forecast_cache }
  after { clear_weather_forecast_cache }

  def create_hook(status: 'enabled', for_account: account)
    for_account.hooks.create!(app_id: 'weather_forecast', status: status,
                              settings: { 'city_name' => 'Rio de Janeiro', 'region' => 'Rio de Janeiro', 'country_code' => 'BR',
                                          'latitude' => -22.9068, 'longitude' => -43.1729, 'timezone' => 'America/Sao_Paulo' })
  end

  describe 'settings' do
    it 'is for administrators only' do
      get path
      expect(response).to have_http_status(:unauthorized)

      get path, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)

      patch path, params: { weather_forecast: { enabled: true, city: city } }, headers: agent.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unauthorized)

      get "#{path}/cities", params: { q: 'Rio' }, headers: agent.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
      expect(account.hooks.where(app_id: 'weather_forecast')).to be_empty
    end

    it 'shows an empty configuration' do
      get path, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to include('configured' => false, 'enabled' => false, 'city' => nil, 'timezones' => [])
    end

    it 'saves the city with 4 decimals and turns the forecast on and off' do
      patch path, params: { weather_forecast: { enabled: true, city: city } }, headers: admin.create_new_auth_token, as: :json

      expect(response).to have_http_status(:ok)
      body = response.parsed_body
      expect(body).to include('configured' => true, 'enabled' => true)
      expect(body['city']).to include('city_name' => 'Rio de Janeiro', 'latitude' => -22.9068, 'longitude' => -43.1729,
                                      'timezone' => 'America/Sao_Paulo', 'country_code' => 'BR')
      expect(body['timezones']).to include('America/Manaus')

      patch path, params: { weather_forecast: { enabled: false } }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:ok)
      hook = account.hooks.find_by(app_id: 'weather_forecast')
      expect(hook).to be_disabled
      expect(hook.settings['city_name']).to eq('Rio de Janeiro')
    end

    it 'guesses the zone when the chosen one is not valid' do
      manaus = city.merge(name: 'Manaus', latitude: -3.119, longitude: -60.0217, timezone: 'Mars/Base')
      patch path, params: { weather_forecast: { enabled: true, city: manaus } }, headers: admin.create_new_auth_token, as: :json

      expect(response.parsed_body.dig('city', 'timezone')).to eq('America/Manaus')
    end

    it 'refuses to turn on without a valid city' do
      patch path, params: { weather_forecast: { enabled: true } }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('city_required')

      patch path, params: { weather_forecast: { enabled: true, city: city.merge(latitude: 'abc') } }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)

      patch path, params: { weather_forecast: { enabled: true, city: city.merge(latitude: 120) } }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:unprocessable_entity)
      expect(account.hooks.where(app_id: 'weather_forecast')).to be_empty
    end

    it 'cannot be created or changed through the generic hooks endpoint' do
      post "/api/v1/accounts/#{account.id}/integrations/hooks",
           params: { hook: { app_id: 'weather_forecast', settings: { city_name: 'X' } } }, headers: admin.create_new_auth_token, as: :json
      expect(response).to have_http_status(:not_found)
    end

    it 'searches cities on the server' do
      stub_request(:get, %r{\Ahttps://nominatim\.openstreetmap\.org/search\?})
        .to_return(status: 200, body: [{ 'lat' => '-22.5050', 'lon' => '-43.1786', 'name' => 'Petrópolis',
                                         'address' => { 'town' => 'Petrópolis', 'state' => 'Rio de Janeiro', 'country_code' => 'br' } }].to_json)

      get "#{path}/cities", params: { q: 'Petrópolis' }, headers: admin.create_new_auth_token

      expect(response).to have_http_status(:ok)
      expect(response.parsed_body['payload'].first).to include('name' => 'Petrópolis', 'timezone' => 'America/Sao_Paulo')
    end

    it 'answers friendly errors from the city search' do
      get "#{path}/cities", params: { q: 'a' }, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:unprocessable_entity)
      expect(response.parsed_body['error']).to eq('query_too_short')

      stub_request(:get, /nominatim/).to_timeout
      get "#{path}/cities", params: { q: 'Curitiba' }, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body['error']).to eq('unavailable')
    end

    it 'lists the app with its status in the integrations list' do
      create_hook
      get "/api/v1/accounts/#{account.id}/integrations/apps", headers: admin.create_new_auth_token

      app = response.parsed_body['payload'].find { |item| item['id'] == 'weather_forecast' }
      expect(app).to include('enabled' => true, 'name' => 'Weather forecast')
    end

    it 'is refused when the integrations module is off' do
      account.disable_features!('integrations')
      get path, headers: admin.create_new_auth_token
      expect(response).to have_http_status(:forbidden)
    end
  end

  describe 'forecast' do
    it 'needs a signed in user of the account' do
      get "#{path}/forecast"
      expect(response).to have_http_status(:unauthorized)

      other = create(:user, account: create(:account), role: :administrator)
      get "#{path}/forecast", headers: other.create_new_auth_token
      expect(response).to have_http_status(:unauthorized)
    end

    it 'answers enabled false without the integration, turned off or with the module off' do
      get "#{path}/forecast", headers: agent.create_new_auth_token
      expect(response).to have_http_status(:ok)
      expect(response.parsed_body).to eq('enabled' => false)

      create_hook(status: 'disabled')
      get "#{path}/forecast", headers: agent.create_new_auth_token
      expect(response.parsed_body).to eq('enabled' => false)

      account.hooks.find_by(app_id: 'weather_forecast').update!(status: 'enabled')
      account.disable_features!('integrations')
      get "#{path}/forecast", headers: agent.create_new_auth_token
      expect(response.parsed_body).to eq('enabled' => false)
    end

    it 'shows today and the next 7 days to every user, asking MET only once' do
      create_hook
      stub = stub_request(:get, met_url).to_return(status: 200, body: met_body(start: Time.utc(2026, 12, 22)).to_json,
                                                   headers: { 'Content-Type' => 'application/json' })

      travel_to(Time.utc(2026, 12, 22, 0, 30)) do
        get "#{path}/forecast", headers: agent.create_new_auth_token
        get "#{path}/forecast", headers: admin.create_new_auth_token
      end

      expect(stub).to have_been_requested.once
      body = response.parsed_body
      expect(body).to include('enabled' => true, 'timezone' => 'America/Sao_Paulo')
      expect(body['city']).to include('name' => 'Rio de Janeiro', 'region' => 'Rio de Janeiro')
      expect(body['current']).to include('temperature' => 20.0)
      expect(body.dig('today', 'date')).to eq('2026-12-21')
      expect(body['days'].size).to eq(7)
      expect(body).not_to have_key('latitude')
    end

    it 'answers unavailable when MET does not answer' do
      create_hook
      stub_request(:get, met_url).to_return(status: 500)

      get "#{path}/forecast", headers: agent.create_new_auth_token

      expect(response).to have_http_status(:service_unavailable)
      expect(response.parsed_body).to include('enabled' => true, 'error' => 'unavailable')
    end
  end
end
