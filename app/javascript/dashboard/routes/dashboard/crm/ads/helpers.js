// Shared by the ads list, the ads report and the ad page.
import { toIntlLocale } from '../../settings/reports/helpers/reportDates';

// 0 means "all time".
export const PERIOD_DAYS = [7, 30, 90, 0];
export const DEFAULT_PERIOD = 30;

export const periodParams = days => (days ? { days } : {});

const PLATFORM_ICONS = {
  instagram: 'i-ri-instagram-fill',
  google: 'i-ri-google-fill',
};
export const platformIcon = platform =>
  PLATFORM_ICONS[platform] || 'i-ri-facebook-circle-fill';

// Share of the people who clicked that became a sale, rounded.
export const conversionPercent = metrics =>
  metrics?.contacts ? Math.round((metrics.won / metrics.contacts) * 100) : 0;

// Only web links open in a new tab.
export const safeLink = url => {
  try {
    const link = new URL(url);
    return ['http:', 'https:'].includes(link.protocol) ? link.href : null;
  } catch {
    return null;
  }
};

export const browserTimeZone = () =>
  Intl.DateTimeFormat().resolvedOptions().timeZone;

export const formatMoney = (value, currency, locale) =>
  new Intl.NumberFormat(toIntlLocale(locale), {
    style: 'currency',
    currency,
  }).format(value || 0);

export const formatCount = (value, locale) =>
  new Intl.NumberFormat(toIntlLocale(locale)).format(value || 0);

// "200 mil", "200K": fits beside a chart.
export const formatShortNumber = (value, locale) =>
  new Intl.NumberFormat(toIntlLocale(locale), {
    notation: 'compact',
    maximumFractionDigits: 1,
  }).format(value || 0);

// 3.5 -> "3,5x": how many times the spend came back as sales.
export const formatReturn = (value, locale) =>
  `${new Intl.NumberFormat(toIntlLocale(locale), {
    minimumFractionDigits: 1,
    maximumFractionDigits: 2,
  }).format(value)}x`;

// More days than a chart can show become weeks: { date: first day, ... }.
export const MAX_DAILY_BARS = 92;
export const chartDays = daily => {
  if (daily.length <= MAX_DAILY_BARS) return daily;
  const weeks = [];
  daily.forEach((day, index) => {
    if (index % 7 === 0) weeks.push({ date: day.date, spend: 0, revenue: 0 });
    const week = weeks.at(-1);
    week.spend = Math.round((week.spend + day.spend) * 100) / 100;
    week.revenue = Math.round((week.revenue + day.revenue) * 100) / 100;
  });
  return weeks;
};
