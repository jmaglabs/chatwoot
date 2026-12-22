// Greeting and weather card of the Visão geral.
// Symbols are the MET Norway codes (api.met.no, Locationforecast 2.0):
// a base code plus _day, _night or _polartwilight.

const VARIANTS = ['_day', '_night', '_polartwilight'];

export const splitSymbol = code => {
  const value = String(code || '');
  const variant = VARIANTS.find(suffix => value.endsWith(suffix));
  return {
    base: variant ? value.slice(0, -variant.length) : value,
    night: variant === '_night',
  };
};

// Full class names (Tailwind reads them in this file).
const ICONS = {
  sun: 'i-lucide-sun',
  moon: 'i-lucide-moon',
  cloudSun: 'i-lucide-cloud-sun',
  cloudMoon: 'i-lucide-cloud-moon',
  cloud: 'i-lucide-cloud',
  fog: 'i-lucide-cloud-fog',
  drizzle: 'i-lucide-cloud-drizzle',
  rain: 'i-lucide-cloud-rain',
  heavyRain: 'i-lucide-cloud-rain-wind',
  showersDay: 'i-lucide-cloud-sun-rain',
  showersNight: 'i-lucide-cloud-moon-rain',
  thunder: 'i-lucide-cloud-lightning',
  sleet: 'i-lucide-cloud-hail',
  snow: 'i-lucide-cloud-snow',
  heavySnow: 'i-lucide-snowflake',
};

const COLORS = {
  sun: 'text-n-amber-11',
  night: 'text-n-iris-11',
  wet: 'text-n-blue-11',
  storm: 'text-n-violet-11',
  plain: 'text-n-slate-11',
};

const DRY = {
  clearsky: [ICONS.sun, ICONS.moon],
  fair: [ICONS.cloudSun, ICONS.cloudMoon],
  partlycloudy: [ICONS.cloudSun, ICONS.cloudMoon],
};

const wetIcon = (base, night) => {
  if (base.includes('thunder')) return [ICONS.thunder, COLORS.storm];
  if (base.includes('snow')) {
    return [
      base.startsWith('heavy') ? ICONS.heavySnow : ICONS.snow,
      COLORS.wet,
    ];
  }
  if (base.includes('sleet')) return [ICONS.sleet, COLORS.wet];
  if (base.includes('showers')) {
    return [night ? ICONS.showersNight : ICONS.showersDay, COLORS.wet];
  }
  if (base.startsWith('heavy')) return [ICONS.heavyRain, COLORS.wet];
  if (base.startsWith('light')) return [ICONS.drizzle, COLORS.wet];
  return [ICONS.rain, COLORS.wet];
};

// Wet codes of MET; "lights…" covers its two typos
// (lightssleetshowersandthunder, lightssnowshowersandthunder).
const WET_CODE =
  /^(light|lights|heavy)?(rain|sleet|snow)(showers)?(andthunder)?$/;

const UNKNOWN = {
  icon: ICONS.cloud,
  color: COLORS.plain,
  conditionKey: 'WEATHER.CONDITIONS.UNKNOWN',
};

const iconAndColor = (base, night) => {
  if (DRY[base])
    return [DRY[base][night ? 1 : 0], night ? COLORS.night : COLORS.sun];
  if (base === 'cloudy') return [ICONS.cloud, COLORS.plain];
  if (base === 'fog') return [ICONS.fog, COLORS.plain];
  if (WET_CODE.test(base)) return wetIcon(base, night);
  return null;
};

// { icon, color, conditionKey } of a MET symbol code.
export const symbolInfo = code => {
  const { base, night } = splitSymbol(code);
  const found = iconAndColor(base, night);
  if (!found) return UNKNOWN;
  return {
    icon: found[0],
    color: found[1],
    conditionKey: `WEATHER.CONDITIONS.${base.toUpperCase()}`,
  };
};

const isValidZone = timeZone => {
  if (!timeZone) return false;
  try {
    Intl.DateTimeFormat('en-US', { timeZone });
    return true;
  } catch {
    return false;
  }
};

// First valid zone: the account's, then the city's; else the browser's.
export const pickTimeZone = (...zones) => zones.find(isValidZone);

export const hourIn = (date, timeZone) => {
  const hour = new Intl.DateTimeFormat('en-US', {
    hour: 'numeric',
    hourCycle: 'h23',
    timeZone: isValidZone(timeZone) ? timeZone : undefined,
  }).format(date);
  return Number(hour) % 24;
};

// Bom dia 05:00–11:59, Boa tarde 12:00–17:59, Boa noite 18:00–04:59.
export const greetingPeriod = (date, timeZone) => {
  const hour = hourIn(date, timeZone);
  if (hour >= 5 && hour < 12) return 'MORNING';
  if (hour >= 12 && hour < 18) return 'AFTERNOON';
  return 'EVENING';
};

export const firstName = user => {
  const name = [user?.display_name, user?.available_name, user?.name].find(
    value => typeof value === 'string' && value.trim()
  );
  return name ? name.trim().split(/\s+/)[0] : '';
};

const dateFromIso = iso => {
  const [year, month, day] = String(iso).split('-').map(Number);
  return new Date(Date.UTC(year, month - 1, day, 12));
};

const capitalize = text =>
  text ? text.charAt(0).toLocaleUpperCase() + text.slice(1) : text;

// "Ter" for 2026-12-22 (short, without the dot of pt-BR).
export const weekdayShort = (iso, locale) =>
  capitalize(
    new Intl.DateTimeFormat(locale, { weekday: 'short', timeZone: 'UTC' })
      .format(dateFromIso(iso))
      .replace(/\.$/, '')
  );

export const weekdayLong = (iso, locale) =>
  capitalize(
    new Intl.DateTimeFormat(locale, {
      weekday: 'long',
      timeZone: 'UTC',
    }).format(dateFromIso(iso))
  );

export const dayOfMonth = iso => Number(String(iso).split('-')[2]) || '';

// "segunda-feira, 21 de dezembro" in the given zone.
export const longDate = (date, locale, timeZone) =>
  capitalize(
    new Intl.DateTimeFormat(locale, {
      weekday: 'long',
      day: 'numeric',
      month: 'long',
      timeZone: isValidZone(timeZone) ? timeZone : undefined,
    }).format(date)
  );

export const timeIn = (value, locale, timeZone) => {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(locale, {
    hour: '2-digit',
    minute: '2-digit',
    timeZone: isValidZone(timeZone) ? timeZone : undefined,
  }).format(date);
};

export const roundTemperature = value =>
  typeof value === 'number' && Number.isFinite(value)
    ? Math.round(value)
    : null;

// The rain line of a day: chance when MET gives it (only in the Nordic
// region), else the amount in mm; null without data.
export const rainInfo = day => {
  if (!day) return null;
  const chance = day.precipitation_probability;
  if (typeof chance === 'number') {
    return { kind: 'chance', value: Math.round(chance) };
  }
  const amount = day.precipitation_mm;
  if (typeof amount !== 'number') return null;
  if (amount < 0.1) return { kind: 'none', value: 0 };
  const rounded =
    amount < 10 ? Math.round(amount * 10) / 10 : Math.round(amount);
  return { kind: 'amount', value: rounded };
};
