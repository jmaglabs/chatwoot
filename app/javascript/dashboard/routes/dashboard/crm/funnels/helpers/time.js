import { isSameDay } from 'date-fns';

const MINUTE = 60;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

export const DUE_STATES = {
  OVERDUE: 'overdue',
  TODAY: 'today',
  UPCOMING: 'upcoming',
  CLOSED: 'closed',
};

// Biggest whole unit of a duration: 3 days, 5 hours, 12 minutes or "now".
export const durationParts = seconds => {
  const value = Math.max(0, Math.floor(Number(seconds) || 0));
  if (value >= DAY) return { unit: 'days', count: Math.floor(value / DAY) };
  if (value >= HOUR) return { unit: 'hours', count: Math.floor(value / HOUR) };
  if (value >= MINUTE) {
    return { unit: 'minutes', count: Math.floor(value / MINUTE) };
  }
  return { unit: 'now', count: 0 };
};

export const secondsSince = (isoDate, now = new Date()) => {
  if (!isoDate) return 0;
  const time = new Date(isoDate).getTime();
  if (Number.isNaN(time)) return 0;
  return Math.max(0, Math.floor((now.getTime() - time) / 1000));
};

// overdue (red), due today (amber), later (neutral). Cards already won or lost
// are never shown as late.
export const dueState = (dueAt, { now = new Date(), closed = false } = {}) => {
  if (!dueAt) return null;
  const due = new Date(dueAt);
  if (Number.isNaN(due.getTime())) return null;
  if (closed) return DUE_STATES.CLOSED;
  if (due.getTime() < now.getTime()) return DUE_STATES.OVERDUE;
  if (isSameDay(due, now)) return DUE_STATES.TODAY;
  return DUE_STATES.UPCOMING;
};

const intlLocale = locale => (locale || 'en').replace('_', '-');

export const formatDate = (locale, isoDate, options = {}) => {
  if (!isoDate) return '';
  const date = new Date(isoDate);
  if (Number.isNaN(date.getTime())) return '';
  return new Intl.DateTimeFormat(intlLocale(locale), {
    day: 'numeric',
    month: 'short',
    ...options,
  }).format(date);
};

export const formatDateTime = (locale, isoDate) =>
  formatDate(locale, isoDate, {
    year: 'numeric',
    hour: '2-digit',
    minute: '2-digit',
  });

// Value for <input type="datetime-local"> in the browser time zone.
export const toDateTimeInput = isoDate => {
  if (!isoDate) return '';
  const date = new Date(isoDate);
  if (Number.isNaN(date.getTime())) return '';
  const pad = number => String(number).padStart(2, '0');
  return [
    `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}`,
    `${pad(date.getHours())}:${pad(date.getMinutes())}`,
  ].join('T');
};

export const fromDateTimeInput = value => {
  if (!value) return null;
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return null;
  return date.toISOString();
};
