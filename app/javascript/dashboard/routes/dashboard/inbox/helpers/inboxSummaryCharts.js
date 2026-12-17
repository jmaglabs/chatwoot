// Data of the small charts in the panel of the Caixa de Entrada, in the shape
// of the shared BarChart (the same one used in Relatórios):
// { categories: [...], series: [{ id, label, color, data: [...] }] }.
// Numbers come from GET notifications/summary.
import {
  formatReportDate,
  toIntlLocale,
} from 'dashboard/routes/dashboard/settings/reports/helpers/reportDates';

export const VOLUME_PERIODS = ['last_24h', 'last_7d'];

// Same order as Notification::InboxSummaryService::WAITING_BUCKETS.
export const WAITING_BUCKET_KEYS = ['under_1h', '1h_4h', '4h_24h', 'over_24h'];

// Opens the list with the conversations that wait for a reply.
export const WAITING_VIEW = { tab: 'all', reasons: ['waiting'] };

const hourLabel = (at, locale) =>
  new Intl.DateTimeFormat(toIntlLocale(locale), {
    hour: '2-digit',
    minute: '2-digit',
  }).format(new Date(at));

const dayLabel = (at, locale) =>
  formatReportDate(new Date(`${at}T12:00:00`), locale, 'dayMonthNumeric');

// points: [{ at, count }]; hourly "at" is a time, daily "at" is YYYY-MM-DD.
export const buildVolumeChart = (points, period, { label, locale = 'en' }) => {
  const list = Array.isArray(points) ? points : [];
  if (!list.some(point => point.count > 0)) return null;
  const format = period === 'last_7d' ? dayLabel : hourLabel;
  return {
    categories: list.map(point => format(point.at, locale)),
    series: [
      {
        id: 'volume',
        label,
        color: 'rgb(var(--blue-9))',
        data: list.map(point => point.count || 0),
      },
    ],
  };
};

export const volumeTotal = points =>
  (Array.isArray(points) ? points : []).reduce(
    (total, point) => total + (point.count || 0),
    0
  );

// buckets: [{ key, count }]; labels: { [key]: text }.
export const buildWaitingChart = (buckets, { label, labels }) => {
  const counts = Object.fromEntries(
    (Array.isArray(buckets) ? buckets : []).map(bucket => [
      bucket.key,
      bucket.count || 0,
    ])
  );
  if (!WAITING_BUCKET_KEYS.some(key => counts[key] > 0)) return null;
  return {
    categories: WAITING_BUCKET_KEYS.map(key => labels[key] || key),
    series: [
      {
        id: 'waiting',
        label,
        color: 'rgb(var(--amber-9))',
        data: WAITING_BUCKET_KEYS.map(key => counts[key] || 0),
      },
    ],
  };
};
