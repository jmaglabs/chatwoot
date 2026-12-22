import { mount, flushPromises } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import WeatherForecastAPI from 'dashboard/api/integrations/weatherForecast';
import InboxWelcome from '../InboxWelcome.vue';

withFullI18n('pt_BR');

const mocks = vi.hoisted(() => ({
  user: { value: { display_name: 'João Exemplo' } },
  account: { value: { id: 2, reporting_timezone: 'America/Sao_Paulo' } },
  uiSettings: { value: {} },
  updateUISettings: vi.fn(),
}));

vi.mock('dashboard/api/integrations/weatherForecast', () => ({
  default: { forecast: vi.fn() },
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => mocks.user,
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ currentAccount: mocks.account }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    uiSettings: mocks.uiSettings,
    updateUISettings: mocks.updateUISettings,
  }),
}));

const day = (date, extra = {}) => ({
  date,
  symbol: 'partlycloudy_day',
  min: 21.2,
  max: 30.6,
  precipitation_mm: 0,
  precipitation_probability: null,
  ...extra,
});

// Fictitious city and values.
const FORECAST = {
  enabled: true,
  city: { name: 'Cidade Exemplo', region: 'RJ', country: 'Brasil' },
  fetched_at: '2026-12-21T14:10:00Z',
  timezone: 'America/Sao_Paulo',
  current: {
    time: '2026-12-21T14:00:00Z',
    temperature: 27.4,
    symbol: 'rainshowers_day',
  },
  today: day('2026-12-21', {
    precipitation_mm: 2.4,
    symbol: 'rainshowers_day',
  }),
  days: [
    day('2026-12-22', { precipitation_mm: 6.2 }),
    day('2026-12-23', { precipitation_mm: 0.4 }),
    day('2026-12-24'),
    day('2026-12-25'),
    day('2026-12-26'),
    day('2026-12-27', { symbol: 'clearsky_day' }),
    day('2026-12-28', { min: null, max: null }),
  ],
};

const mountWelcome = async () => {
  const wrapper = mount(InboxWelcome, { global: { stubs: { Icon: true } } });
  await flushPromises();
  return wrapper;
};

describe('InboxWelcome', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['Date', 'setInterval', 'clearInterval'] });
    // 11:30 in São Paulo.
    vi.setSystemTime(new Date('2026-12-21T14:30:00Z'));
    mocks.user.value = { display_name: 'João Exemplo' };
    mocks.account.value = { id: 2, reporting_timezone: 'America/Sao_Paulo' };
    mocks.uiSettings.value = {};
    mocks.updateUISettings.mockReset();
    WeatherForecastAPI.forecast.mockReset();
  });

  afterEach(() => vi.useRealTimers());

  it('shows only the greeting when the integration is off', async () => {
    WeatherForecastAPI.forecast.mockResolvedValue({ data: { enabled: false } });
    const wrapper = await mountWelcome();

    expect(wrapper.get('[data-welcome-greeting]').text()).toBe('Bom dia, João');
    expect(wrapper.text()).toContain('Segunda-feira, 21 de dezembro');
    expect(wrapper.find('[data-weather-card]').exists()).toBe(false);
    expect(wrapper.find('[data-weather-toggle]').exists()).toBe(false);
  });

  it('greets by the hour of the account time zone', async () => {
    WeatherForecastAPI.forecast.mockResolvedValue({ data: { enabled: false } });
    mocks.account.value = { id: 2, reporting_timezone: 'Asia/Tokyo' };
    const wrapper = await mountWelcome();

    expect(wrapper.get('[data-welcome-greeting]').text()).toBe(
      'Boa noite, João'
    );
  });

  it('greets without a name when the user has none', async () => {
    WeatherForecastAPI.forecast.mockResolvedValue({ data: { enabled: false } });
    mocks.user.value = {};
    const wrapper = await mountWelcome();

    expect(wrapper.get('[data-welcome-greeting]').text()).toBe('Bom dia');
  });

  it('shows today and the next 7 days with the MET attribution', async () => {
    WeatherForecastAPI.forecast.mockResolvedValue({ data: FORECAST });
    const wrapper = await mountWelcome();
    const card = wrapper.get('[data-weather-card]');

    expect(card.get('[data-weather-now]').text()).toBe('27°');
    expect(card.text()).toContain('Pancadas de chuva');
    expect(card.text()).toContain('Mín. 21° · Máx. 31°');
    expect(card.get('[data-weather-rain]').text()).toBe('Chuva: 2,4 mm');
    expect(card.get('[data-weather-place]').text()).toBe('Cidade Exemplo, RJ');
    expect(card.text()).toContain('Atualizado às 11:10');

    const days = card.findAll('[data-weather-day]');
    expect(days).toHaveLength(7);
    expect(days[0].text()).toContain('Ter');
    expect(days[0].text()).toContain('31°');
    expect(days[0].text()).toContain('6 mm');
    expect(days[0].attributes('aria-label')).toBe(
      'Terça-feira: Parcialmente nublado, mínima 21°, máxima 31°. Chuva: 6,2 mm'
    );
    expect(days[1].text()).not.toContain('mm');
    expect(days[6].text()).toContain('–');

    const links = card.findAll('a').map(link => link.attributes('href'));
    expect(card.text()).toContain('Dados de MET Norway');
    expect(links).toEqual([
      'https://api.met.no/',
      'https://creativecommons.org/licenses/by/4.0/',
    ]);
  });

  it('shows the chance of rain when MET gives it', async () => {
    WeatherForecastAPI.forecast.mockResolvedValue({
      data: {
        ...FORECAST,
        today: day('2026-12-21', { precipitation_probability: 40 }),
      },
    });
    const wrapper = await mountWelcome();

    expect(wrapper.get('[data-weather-rain]').text()).toBe(
      'Chance de chuva: 40%'
    );
  });

  it('shows a friendly message when the forecast is unavailable', async () => {
    WeatherForecastAPI.forecast.mockRejectedValue({
      response: {
        status: 503,
        data: { enabled: true, error: 'unavailable', city: FORECAST.city },
      },
    });
    const wrapper = await mountWelcome();

    expect(wrapper.get('[data-weather-error]').text()).toContain(
      'Previsão indisponível agora'
    );
    expect(wrapper.get('[data-welcome-greeting]').text()).toBe('Bom dia, João');

    WeatherForecastAPI.forecast.mockResolvedValue({ data: FORECAST });
    await wrapper.get('[data-weather-error] button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-weather-error]').exists()).toBe(false);
    expect(wrapper.findAll('[data-weather-day]')).toHaveLength(7);
  });

  it('keeps only the greeting when the request fails without an answer', async () => {
    WeatherForecastAPI.forecast.mockRejectedValue(new Error('Network Error'));
    const wrapper = await mountWelcome();

    expect(wrapper.get('[data-welcome-greeting]').exists()).toBe(true);
    expect(wrapper.find('[data-weather-card]').exists()).toBe(false);
  });

  it('collapses into the current temperature and saves the choice', async () => {
    WeatherForecastAPI.forecast.mockResolvedValue({ data: FORECAST });
    const wrapper = await mountWelcome();

    await wrapper.get('[data-weather-toggle]').trigger('click');
    expect(mocks.updateUISettings).toHaveBeenCalledWith({
      inbox_weather_collapsed: true,
    });

    mocks.uiSettings.value = { inbox_weather_collapsed: true };
    const collapsed = await mountWelcome();
    expect(collapsed.find('[data-weather-card]').exists()).toBe(false);
    expect(collapsed.get('[data-weather-compact]').text()).toBe('27°');
    expect(
      collapsed.get('[data-weather-toggle]').attributes('aria-expanded')
    ).toBe('false');
  });

  it('refreshes the forecast every 30 minutes', async () => {
    WeatherForecastAPI.forecast.mockResolvedValue({ data: FORECAST });
    const wrapper = await mountWelcome();
    expect(WeatherForecastAPI.forecast).toHaveBeenCalledTimes(1);

    vi.advanceTimersByTime(30 * 60 * 1000);
    await flushPromises();
    expect(WeatherForecastAPI.forecast).toHaveBeenCalledTimes(2);
    wrapper.unmount();
  });
});
