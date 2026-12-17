// "Meu desempenho" in the Visão geral: CSAT and personal numbers of the
// signed-in user (GET my_performance). Only formatting lives here.
import { CSAT_RATINGS } from 'shared/constants/messages';

export const MY_PERFORMANCE_PERIODS = ['24h', '7d', '30d'];
export const DEFAULT_MY_PERFORMANCE_PERIOD = '7d';

export const ratingEmoji = rating =>
  CSAT_RATINGS.find(item => item.value === Number(rating))?.emoji || '';

// The app locale is "pt_BR"; Intl wants "pt-BR".
const intlLocale = locale => (locale || 'en').replace('_', '-');

export const formatAverage = (value, locale) => {
  if (value === null || value === undefined || !Number.isFinite(+value)) {
    return null;
  }
  return new Intl.NumberFormat(intlLocale(locale), {
    minimumFractionDigits: 1,
    maximumFractionDigits: 1,
  }).format(Number(value));
};

export const formatRatingDate = (seconds, locale) => {
  if (!seconds) return '';
  return new Intl.DateTimeFormat(intlLocale(locale), {
    day: '2-digit',
    month: 'short',
  }).format(new Date(seconds * 1000));
};

// The emoji of the average: the closest rating.
export const averageEmoji = value =>
  value === null || value === undefined ? '' : ratingEmoji(Math.round(value));
