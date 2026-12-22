/* global axios */
import ApiClient from '../ApiClient';

// "Previsão do tempo": the browser only talks to this server, which calls the
// weather and map services with a cache.
class WeatherForecastAPI extends ApiClient {
  constructor() {
    super('integrations/weather_forecast', { accountScoped: true });
  }

  update({ enabled, city }) {
    const payload = { enabled };
    if (city) {
      payload.city = {
        name: city.name,
        region: city.region,
        country: city.country,
        country_code: city.country_code,
        latitude: city.latitude,
        longitude: city.longitude,
        timezone: city.timezone,
      };
    }
    return axios.patch(this.url, { weather_forecast: payload });
  }

  searchCities(query) {
    return axios.get(`${this.url}/cities`, { params: { q: query } });
  }

  forecast({ signal } = {}) {
    return axios.get(`${this.url}/forecast`, { signal });
  }
}

export default new WeatherForecastAPI();
