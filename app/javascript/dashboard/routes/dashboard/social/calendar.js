// Days of a month as "2026-12-28", in the timezone of the account: the days of
// the calendar are only names, so they are worked out in UTC.
const pad = number => String(number).padStart(2, '0');
const utc = (month, day = 1) => {
  const [year, number] = month.split('-').map(Number);
  return new Date(Date.UTC(year, number - 1, day));
};

export const dayOf = date => date.toISOString().slice(0, 10);

export const isMonth = text => /^\d{4}-(0[1-9]|1[0-2])$/.test(text || '');

// The day of a Unix time in the timezone.
export const dayIn = (time, timeZone) => {
  const parts = new Intl.DateTimeFormat('en-US', {
    timeZone,
    year: 'numeric',
    month: 'numeric',
    day: 'numeric',
  }).formatToParts(new Date(time * 1000));
  const part = type => parts.find(item => item.type === type).value;
  return `${part('year')}-${pad(part('month'))}-${pad(part('day'))}`;
};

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
