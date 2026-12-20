import { fromUnixTime, isSameYear } from 'date-fns';
import { useLocale } from './useLocale';

// Cache formatters by locale since this runs in the render path.
const formatters = new Map();

// 12-hour languages keep "9:05 AM"; 24-hour ones read "09:05".
const usesTwelveHourClock = locale => {
  const { hourCycle, hour12 } = new Intl.DateTimeFormat(locale, {
    hour: 'numeric',
  }).resolvedOptions();
  return hour12 ?? ['h11', 'h12'].includes(hourCycle);
};

const formatterFor = (locale, withYear) => {
  const key = `${locale}/${withYear ? 'year' : 'short'}`;
  if (!formatters.has(key)) {
    formatters.set(
      key,
      new Intl.DateTimeFormat(locale, {
        day: 'numeric',
        month: 'short',
        ...(withYear ? { year: 'numeric' } : {}),
        hour: usesTwelveHourClock(locale) ? 'numeric' : '2-digit',
        minute: '2-digit',
        // `fa` and `th` would otherwise use other calendars.
        calendar: 'gregory',
      })
    );
  }
  return formatters.get(key);
};

/**
 * Formats a Unix timestamp the way a message shows its time, in the user's
 * dashboard language: "Dec 20, 12:01 AM" in English, "20 de dez., 00:01" in
 * Portuguese. The year is added when it is not the current year.
 *
 * @param {number} time - Unix timestamp.
 * @param {Object} [options]
 * @param {string} [options.locale='en'] - BCP 47 locale tag.
 * @param {boolean} [options.alwaysYear=false] - Always show the year.
 * @param {Date} [options.now=new Date()] - Reference for "this year".
 * @returns {string} Formatted date, or '' without a timestamp.
 */
export const formatMessageTimestamp = (
  time,
  { locale = 'en', alwaysYear = false, now = new Date() } = {}
) => {
  if (!time) return '';
  const date = fromUnixTime(time);
  const withYear = alwaysYear || !isSameYear(date, now);
  return formatterFor(locale, withYear).format(date);
};

/**
 * Composable version of formatMessageTimestamp, bound to the dashboard
 * language.
 *
 * @example
 * const messageTime = useMessageTimestamp();
 * messageTime(1766188860); // "20 de dez., 00:01"
 */
export function useMessageTimestamp({ alwaysYear = false } = {}) {
  const { resolvedLocale } = useLocale();
  return time =>
    formatMessageTimestamp(time, { locale: resolvedLocale.value, alwaysYear });
}
