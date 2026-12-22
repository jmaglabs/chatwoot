import WeatherForecastAPI from '../../integrations/weatherForecast';
import ApiClient from '../../ApiClient';

describe('#WeatherForecastAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    window.axios = axiosMock;
    Object.values(axiosMock).forEach(mock => mock.mockClear());
  });

  afterEach(() => {
    window.axios = originalAxios;
  });

  it('creates correct instance', () => {
    expect(WeatherForecastAPI).toBeInstanceOf(ApiClient);
    expect(WeatherForecastAPI.url).toContain('integrations/weather_forecast');
    ['get', 'update', 'searchCities', 'forecast'].forEach(method =>
      expect(WeatherForecastAPI).toHaveProperty(method)
    );
  });

  it('saves the city with the API field names', () => {
    WeatherForecastAPI.update({
      enabled: true,
      city: {
        name: 'Cidade Exemplo',
        region: 'Estado',
        country: 'Brasil',
        country_code: 'BR',
        latitude: -22.65,
        longitude: -43.03,
        timezone: 'America/Sao_Paulo',
        timezones: ['America/Sao_Paulo'],
      },
    });

    expect(axiosMock.patch).toHaveBeenCalledWith(WeatherForecastAPI.url, {
      weather_forecast: {
        enabled: true,
        city: {
          name: 'Cidade Exemplo',
          region: 'Estado',
          country: 'Brasil',
          country_code: 'BR',
          latitude: -22.65,
          longitude: -43.03,
          timezone: 'America/Sao_Paulo',
        },
      },
    });
  });

  it('turns off without sending a city', () => {
    WeatherForecastAPI.update({ enabled: false });

    expect(axiosMock.patch).toHaveBeenCalledWith(WeatherForecastAPI.url, {
      weather_forecast: { enabled: false },
    });
  });

  it('searches cities through the server', () => {
    WeatherForecastAPI.searchCities('Cidade');

    expect(axiosMock.get).toHaveBeenCalledWith(
      `${WeatherForecastAPI.url}/cities`,
      { params: { q: 'Cidade' } }
    );
  });

  it('reads the forecast with an abort signal', () => {
    const signal = new AbortController().signal;
    WeatherForecastAPI.forecast({ signal });

    expect(axiosMock.get).toHaveBeenCalledWith(
      `${WeatherForecastAPI.url}/forecast`,
      { signal }
    );
  });
});
