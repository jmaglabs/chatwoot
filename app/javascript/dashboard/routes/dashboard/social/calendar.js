// Days of a month as "2026-12-28", in the timezone of the account: the days of
// the calendar are only names, so they are worked out in UTC.
const pad = number => String(number).padStart(2, '0');
const utc = (month, day = 1) => {
  const [year, number] = month.split('-').map(Number);
  return new Date(Date.UTC(year, number - 1, day));
};

export const dayOf = date => date.toISOString().slice(0, 10);

export const isMonth = text => /^\d{4}-(0[1-9]|1[0-2])$/.test(text || '');

// "2026-12-28T14:30": what the clock of the timezone shows at a Unix time.
export const clockIn = (time, timeZone) => {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone,
    hourCycle: 'h23',
    year: 'numeric',
    month: 'numeric',
    day: 'numeric',
    hour: 'numeric',
    minute: 'numeric',
  }).formatToParts(new Date(time * 1000));
  const part = type => pad(parts.find(item => item.type === type).value);
  return `${part('year')}-${part('month')}-${part('day')}T${part('hour')}:${part('minute')}`;
};

// The day of a Unix time in the timezone.
export const dayIn = (time, timeZone) => clockIn(time, timeZone).slice(0, 10);

export const moveMonth = (month, step) => {
  const date = utc(month);
  date.setUTCMonth(date.getUTCMonth() + step);
  return dayOf(date).slice(0, 7);
};

// Whole weeks, from Sunday to Saturday, that show the month.
export const weeksOf = month => {
  const first = utc(month);
  const last = utc(moveMonth(month, 1), 0);
  const cells = first.getUTCDay() + last.getUTCDate();
  return Array.from({ length: Math.ceil(cells / 7) }, (_, week) =>
    Array.from({ length: 7 }, (__, weekday) => {
      const day = dayOf(utc(month, 1 - first.getUTCDay() + week * 7 + weekday));
      return { day, isInMonth: day.startsWith(month) };
    })
  );
};

export const formatDay = (day, locale, options) =>
  new Intl.DateTimeFormat(locale, { ...options, timeZone: 'UTC' }).format(
    new Date(`${day}T00:00:00Z`)
  );

export const formatTime = (time, locale, timeZone) =>
  new Intl.DateTimeFormat(locale, {
    dateStyle: 'medium',
    timeStyle: 'short',
    timeZone,
  }).format(new Date(time * 1000));

// "2026-12-30T14:30", or only the day, as it was typed: it has no timezone.
export const formatMoment = (text, locale) =>
  new Intl.DateTimeFormat(locale, {
    dateStyle: 'medium',
    timeStyle: text.includes('T') ? 'short' : undefined,
    timeZone: 'UTC',
  }).format(new Date(text.includes('T') ? `${text}Z` : text));

// Such as "Horário de Brasília".
export const timezoneName = (timeZone, locale) =>
  new Intl.DateTimeFormat(locale, { timeZone, timeZoneName: 'longGeneric' })
    .formatToParts()
    .find(({ type }) => type === 'timeZoneName').value;

// The next full hour that is at least half an hour away.
export const nextHourIn = timeZone =>
  `${clockIn(Date.now() / 1000 + 1.5 * 3600, timeZone).slice(0, 13)}:00`;

// From Sunday, the 0. 4 January 1970 was one.
export const weekdayNames = (locale, weekday) =>
  Array.from({ length: 7 }, (_, day) =>
    formatDay(`1970-01-${pad(4 + day)}`, locale, { weekday })
  );
