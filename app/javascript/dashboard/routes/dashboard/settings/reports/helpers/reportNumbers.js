import { toIntlLocale } from './reportDates';

// A rate from the API (66.7 means 66.7 %) in the interface language, or null
// when there is no rate (nothing closed yet).
export const formatReportPercent = (rate, locale) => {
  if (rate === null || rate === undefined) return null;
  const value = Number(rate);
  if (!Number.isFinite(value)) return null;
  return new Intl.NumberFormat(toIntlLocale(locale), {
    style: 'percent',
    maximumFractionDigits: 1,
  }).format(value / 100);
};

// Part of a total as a rate (0-100) with one decimal, or null without a total.
export const shareOf = (part, total) =>
  total ? Math.round((part * 1000) / total) / 10 : null;
