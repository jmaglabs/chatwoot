import enWeather from 'dashboard/i18n/locale/en/weather.json';
import ptWeather from 'dashboard/i18n/locale/pt_BR/weather.json';
import {
  firstName,
  greetingPeriod,
  pickTimeZone,
  rainInfo,
  roundTemperature,
  splitSymbol,
  symbolInfo,
  weekdayShort,
} from '../weatherForecast';

// Official list of MET Norway (Locationforecast 2.0), with its two typos.
const MET_CODES = [
  'clearsky',
  'cloudy',
  'fair',
  'fog',
  'heavyrain',
  'heavyrainandthunder',
  'heavyrainshowers',
  'heavyrainshowersandthunder',
  'heavysleet',
  'heavysleetandthunder',
  'heavysleetshowers',
  'heavysleetshowersandthunder',
  'heavysnow',
  'heavysnowandthunder',
  'heavysnowshowers',
  'heavysnowshowersandthunder',
  'lightrain',
  'lightrainandthunder',
  'lightrainshowers',
  'lightrainshowersandthunder',
  'lightsleet',
  'lightsleetandthunder',
  'lightsleetshowers',
  'lightsnow',
  'lightsnowandthunder',
  'lightsnowshowers',
  'lightssleetshowersandthunder',
  'lightssnowshowersandthunder',
  'partlycloudy',
  'rain',
  'rainandthunder',
  'rainshowers',
  'rainshowersandthunder',
  'sleet',
  'sleetandthunder',
  'sleetshowers',
  'sleetshowersandthunder',
  'snow',
  'snowandthunder',
  'snowshowers',
  'snowshowersandthunder',
];

describe('weatherForecast helpers', () => {
  it('splits the day, night and polar twilight variants', () => {
    expect(splitSymbol('clearsky_day')).toEqual({
      base: 'clearsky',
      night: false,
    });
    expect(splitSymbol('fair_night')).toEqual({ base: 'fair', night: true });
    expect(splitSymbol('rainshowers_polartwilight')).toEqual({
      base: 'rainshowers',
      night: false,
    });
    expect(splitSymbol('cloudy')).toEqual({ base: 'cloudy', night: false });
  });

  it('has a translated name and an icon for every MET code', () => {
    expect(MET_CODES).toHaveLength(41);
    MET_CODES.forEach(code => {
      const info = symbolInfo(code);
      const key = code.toUpperCase();
      expect(info.conditionKey).toBe(`WEATHER.CONDITIONS.${key}`);
      expect(info.icon).toMatch(/^i-lucide-/);
      expect(enWeather.WEATHER.CONDITIONS[key]).toBeTruthy();
      expect(ptWeather.WEATHER.CONDITIONS[key]).toBeTruthy();
    });
  });

  it('picks day and night icons', () => {
    expect(symbolInfo('clearsky_day').icon).toBe('i-lucide-sun');
    expect(symbolInfo('clearsky_night').icon).toBe('i-lucide-moon');
    expect(symbolInfo('partlycloudy_night').icon).toBe('i-lucide-cloud-moon');
    expect(symbolInfo('rainshowers_day').icon).toBe('i-lucide-cloud-sun-rain');
    expect(symbolInfo('heavyrainandthunder').icon).toBe(
      'i-lucide-cloud-lightning'
    );
    expect(symbolInfo('lightsnow').icon).toBe('i-lucide-cloud-snow');
    expect(symbolInfo('heavysnow').icon).toBe('i-lucide-snowflake');
  });

  it('falls back to a plain cloud for unknown or empty codes', () => {
    ['', null, 'tornado_day'].forEach(code =>
      expect(symbolInfo(code)).toEqual({
        icon: 'i-lucide-cloud',
        color: 'text-n-slate-11',
        conditionKey: 'WEATHER.CONDITIONS.UNKNOWN',
      })
    );
  });

  it('greets by the hour of the given time zone', () => {
    // 2026-12-21 14:30 UTC = 11:30 in São Paulo, 14:30 in London.
    const date = new Date('2026-12-21T14:30:00Z');
    expect(greetingPeriod(date, 'America/Sao_Paulo')).toBe('MORNING');
    expect(greetingPeriod(date, 'Europe/London')).toBe('AFTERNOON');
    expect(greetingPeriod(date, 'Asia/Tokyo')).toBe('EVENING');
    expect(
      greetingPeriod(new Date('2026-12-21T07:30:00Z'), 'America/Sao_Paulo')
    ).toBe('EVENING');
    expect(
      greetingPeriod(new Date('2026-12-21T08:00:00Z'), 'America/Sao_Paulo')
    ).toBe('MORNING');
  });

  it('uses the first valid time zone', () => {
    expect(pickTimeZone(undefined, 'Not/AZone', 'America/Manaus')).toBe(
      'America/Manaus'
    );
    expect(pickTimeZone(null, '')).toBeUndefined();
  });

  it('takes the first name of the user', () => {
    expect(firstName({ display_name: '  Maria  Souza ' })).toBe('Maria');
    expect(firstName({ display_name: '', name: 'João Lima' })).toBe('João');
    expect(firstName({})).toBe('');
    expect(firstName(null)).toBe('');
  });

  it('writes a short weekday without the dot', () => {
    expect(weekdayShort('2026-12-22', 'pt-BR')).toBe('Ter');
    expect(weekdayShort('2026-12-27', 'pt-BR')).toBe('Dom');
    expect(weekdayShort('2026-12-22', 'en')).toBe('Tue');
  });

  it('rounds temperatures and ignores missing values', () => {
    expect(roundTemperature(25.6)).toBe(26);
    expect(roundTemperature(-0.4)).toBe(-0);
    expect(roundTemperature(null)).toBeNull();
    expect(roundTemperature(undefined)).toBeNull();
  });

  it('prefers the chance of rain and else the amount', () => {
    expect(
      rainInfo({ precipitation_probability: 42.4, precipitation_mm: 3 })
    ).toEqual({ kind: 'chance', value: 42 });
    expect(rainInfo({ precipitation_mm: 2.34 })).toEqual({
      kind: 'amount',
      value: 2.3,
    });
    expect(rainInfo({ precipitation_mm: 12.6 })).toEqual({
      kind: 'amount',
      value: 13,
    });
    expect(rainInfo({ precipitation_mm: 0 })).toEqual({
      kind: 'none',
      value: 0,
    });
    expect(rainInfo({})).toBeNull();
    expect(rainInfo(null)).toBeNull();
  });
});
