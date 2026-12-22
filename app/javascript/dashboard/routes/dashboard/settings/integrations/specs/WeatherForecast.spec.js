import { mount, flushPromises } from '@vue/test-utils';
import WeatherForecast from '../WeatherForecast.vue';
import WeatherForecastAPI from 'dashboard/api/integrations/weatherForecast';

const mocks = vi.hoisted(() => ({ dispatch: vi.fn(), alert: vi.fn() }));

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
}));
vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/api/integrations/weatherForecast', () => ({
  default: { get: vi.fn(), update: vi.fn(), searchCities: vi.fn() },
}));
vi.mock(
  'dashboard/routes/dashboard/settings/components/BaseSettingsHeader.vue',
  () => ({ default: { template: '<header />' } })
);

// Fictitious places only.
const EMPTY = {
  configured: false,
  enabled: false,
  city: null,
  timezones: [],
  updated_at: null,
};
const SAVED = {
  configured: true,
  enabled: true,
  city: {
    city_name: 'Cidade Exemplo',
    region: 'RJ',
    country: 'Brasil',
    country_code: 'BR',
    latitude: -22.65,
    longitude: -43.03,
    timezone: 'America/Sao_Paulo',
  },
  timezones: ['America/Manaus', 'America/Sao_Paulo'],
  updated_at: '2026-12-21T12:00:00Z',
};
const RESULT = {
  name: 'Vila Exemplo',
  region: 'AM',
  country: 'Brasil',
  country_code: 'BR',
  latitude: -3.1,
  longitude: -60.02,
  timezone: 'America/Manaus',
  timezones: ['America/Manaus', 'America/Sao_Paulo'],
};

const mountPage = async () => {
  const wrapper = mount(WeatherForecast, {
    global: {
      stubs: {
        SettingsLayout: {
          template: '<div><slot name="header"/><slot name="body"/></div>',
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const queryInput = wrapper =>
  wrapper.find('input[placeholder="WEATHER.SETTINGS.SEARCH_PLACEHOLDER"]');

describe('Weather forecast settings', () => {
  beforeEach(() => {
    mocks.dispatch.mockReset().mockResolvedValue();
    mocks.alert.mockReset();
    WeatherForecastAPI.get.mockReset().mockResolvedValue({ data: EMPTY });
    WeatherForecastAPI.update.mockReset();
    WeatherForecastAPI.searchCities.mockReset();
  });

  it('shows the saved city and the sources', async () => {
    WeatherForecastAPI.get.mockResolvedValue({ data: SAVED });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'weather-city').text()).toBe(
      'Cidade Exemplo, RJ, Brasil'
    );
    const hrefs = wrapper.findAll('a').map(link => link.attributes('href'));
    expect(hrefs).toEqual([
      'https://api.met.no/doc/TermsOfService',
      'https://www.openstreetmap.org/copyright',
    ]);
    expect(wrapper.find('select').element.value).toBe('America/Sao_Paulo');
  });

  it('asks for a city before turning on', async () => {
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'weather-city').text()).toBe(
      'WEATHER.SETTINGS.NO_CITY'
    );
    await byTestId(wrapper, 'weather-enabled').trigger('click');
    await byTestId(wrapper, 'weather-save').trigger('click');

    expect(WeatherForecastAPI.update).not.toHaveBeenCalled();
    expect(byTestId(wrapper, 'weather-save-error').text()).toBe(
      'WEATHER.SETTINGS.CITY_REQUIRED'
    );
  });

  it('searches only on submit and saves the chosen city with its zone', async () => {
    WeatherForecastAPI.searchCities.mockResolvedValue({
      data: { payload: [RESULT] },
    });
    WeatherForecastAPI.update.mockResolvedValue({
      data: {
        ...SAVED,
        city: { ...SAVED.city, city_name: 'Vila Exemplo', region: 'AM' },
      },
    });
    const wrapper = await mountPage();

    await queryInput(wrapper).setValue('Vila');
    expect(WeatherForecastAPI.searchCities).not.toHaveBeenCalled();

    await byTestId(wrapper, 'weather-search').trigger('submit');
    await flushPromises();
    expect(WeatherForecastAPI.searchCities).toHaveBeenCalledWith('Vila');

    await byTestId(wrapper, 'weather-choose').trigger('click');
    expect(byTestId(wrapper, 'weather-city').text()).toBe(
      'Vila Exemplo, AM, Brasil'
    );
    expect(wrapper.find('select').element.value).toBe('America/Manaus');

    await wrapper.find('select').setValue('America/Sao_Paulo');
    await byTestId(wrapper, 'weather-enabled').trigger('click');
    await byTestId(wrapper, 'weather-save').trigger('click');
    await flushPromises();

    expect(WeatherForecastAPI.update).toHaveBeenCalledWith({
      enabled: true,
      city: { ...RESULT, timezone: 'America/Sao_Paulo' },
    });
    expect(mocks.alert).toHaveBeenCalledWith('WEATHER.SETTINGS.SAVED');
    expect(mocks.dispatch).toHaveBeenCalledWith('integrations/get');
  });

  it('tells when no city was found', async () => {
    WeatherForecastAPI.searchCities.mockResolvedValue({
      data: { payload: [] },
    });
    const wrapper = await mountPage();

    await queryInput(wrapper).setValue('Lugar Nenhum');
    await byTestId(wrapper, 'weather-search').trigger('submit');
    await flushPromises();

    expect(byTestId(wrapper, 'weather-no-results').exists()).toBe(true);
  });

  it('does not search with one letter', async () => {
    const wrapper = await mountPage();

    await queryInput(wrapper).setValue('a');
    await byTestId(wrapper, 'weather-search').trigger('submit');

    expect(WeatherForecastAPI.searchCities).not.toHaveBeenCalled();
    expect(byTestId(wrapper, 'weather-search-error').text()).toBe(
      'WEATHER.SETTINGS.QUERY_TOO_SHORT'
    );
  });

  it.each([
    ['busy', 'WEATHER.SETTINGS.BUSY'],
    ['unavailable', 'WEATHER.SETTINGS.SEARCH_ERROR'],
    [undefined, 'WEATHER.SETTINGS.SEARCH_ERROR'],
  ])('explains the search error %s', async (code, message) => {
    WeatherForecastAPI.searchCities.mockRejectedValue({
      response: { data: { error: code } },
    });
    const wrapper = await mountPage();

    await queryInput(wrapper).setValue('Vila');
    await byTestId(wrapper, 'weather-search').trigger('submit');
    await flushPromises();

    expect(byTestId(wrapper, 'weather-search-error').text()).toBe(message);
  });

  it('turns off and keeps the city', async () => {
    WeatherForecastAPI.get.mockResolvedValue({ data: SAVED });
    WeatherForecastAPI.update.mockResolvedValue({
      data: { ...SAVED, enabled: false },
    });
    const wrapper = await mountPage();

    await byTestId(wrapper, 'weather-enabled').trigger('click');
    await byTestId(wrapper, 'weather-save').trigger('click');
    await flushPromises();

    expect(WeatherForecastAPI.update).toHaveBeenCalledWith({
      enabled: false,
      city: expect.objectContaining({
        name: 'Cidade Exemplo',
        timezone: 'America/Sao_Paulo',
      }),
    });
  });

  it('shows an error when the settings do not load', async () => {
    WeatherForecastAPI.get.mockRejectedValue(new Error('fail'));
    const wrapper = await mountPage();

    expect(wrapper.text()).toContain('WEATHER.SETTINGS.LOAD_ERROR');
    expect(byTestId(wrapper, 'weather-save').exists()).toBe(false);
  });
});
