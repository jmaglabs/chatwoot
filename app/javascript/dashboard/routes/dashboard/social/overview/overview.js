// What the overview of the Social media system works out from the numbers of
// the API (Social::Overview): the period, how a number moved against the
// period before, what waits for the person and the shape the charts read.
// No text and no class here: the components own them.
import {
  formatReportDate,
  toIntlLocale,
} from '../../settings/reports/helpers/reportDates';
import { shareOf } from '../../settings/reports/helpers/reportNumbers';
import { dayIn } from '../calendar';

export const PERIODS = [7, 30, 90];
export const DEFAULT_PERIOD = 30;

export const periodOf = value => {
  const days = Number(value);
  return PERIODS.includes(days) ? days : DEFAULT_PERIOD;
};

// A day of the API ('YYYY-MM-DD', already in the time of the account) at noon
// of this computer, so that no time zone shows it as the day before.
export const dayOf = date => new Date(`${date}T12:00:00`);

// The day of a moment of the API (seconds since 1970) as the account lives it,
// the same one the numbers of the period were counted in: a post of 22:30 is
// not of the day after for who opens the page somewhere else.
export const dateIn = (time, timeZone, locale) =>
  time ? formatReportDate(dayOf(dayIn(time, timeZone)), locale) : '';

// One color per thing, the same in every chart and in both themes. The
// comments are one hue in two steps, answered the strong one: the two parts of
// one total, told apart by how light they are and not only by the hue. Spend
// is the amber the ads report already draws it in.
export const COLORS = {
  answered: 'rgb(var(--teal-11))',
  unanswered: 'rgb(var(--teal-8))',
  instagram: 'rgb(var(--ruby-9))',
  facebook: 'rgb(var(--blue-9))',
  spend: 'rgb(var(--amber-9))',
  conversations: 'rgb(var(--iris-9))',
};

const missing = value => value === null || value === undefined;

// How a number of the period moved against the period before, or null when
// there is nothing to compare (a side missing, or nothing on both).
//   direction  'up', 'down' or 'same' (less than 1% apart)
//   percent    how far, without a sign; null when it came from nothing
//   good       whether the move helps (more answers, less time to answer);
//              null when it has no side
export const changeOf = (
  pair,
  { lowerIsBetter = false, neutral = false } = {}
) => {
  const { value, previous } = pair || {};
  if (missing(value) || missing(previous)) return null;
  if (!value && !previous) return null;

  const sideOf = direction => {
    if (neutral || direction === 'same') return null;
    return (direction === 'up') !== lowerIsBetter;
  };
  if (!previous) return { direction: 'up', percent: null, good: sideOf('up') };

  const percent = Math.round((Math.abs(value - previous) / previous) * 100);
  let direction = 'same';
  if (percent) direction = value > previous ? 'up' : 'down';
  return { direction, percent, good: sideOf(direction) };
};

// Parts of totals as rates (0 to 100) of the period and of the one before,
// each null without a total.
export const ratePair = (part, total) => ({
  value: shareOf(part?.value || 0, total?.value),
  previous: shareOf(part?.previous || 0, total?.previous),
});

// What a tile shows when there is no number (no answer yet, no rating).
export const NOTHING = '—';

// A number of the period as a tile of the overview: the number as text, how
// it moved and the number of the days before.
//   format   how the number reads
//   options  the ones of changeOf and `percent: false` for a rate or an
//            average, where "how far it moved" would mislead
export const tileOf = (
  key,
  label,
  pair,
  format,
  { percent = true, ...options } = {}
) => {
  const change = changeOf(pair, options);
  return {
    key,
    label,
    value: missing(pair?.value) ? NOTHING : format(pair.value),
    change,
    percent,
    before: change ? format(pair.previous) : '',
  };
};

const partsOf = (inboxes, field) =>
  (inboxes || [])
    .filter(inbox => inbox[field] > 0)
    .map(inbox => ({ id: inbox.id, count: inbox[field] }))
    .sort((a, b) => b.count - a.count);

// What waits for the person right now, what stops the work first. Only what
// has something. `page` says where it is solved and `filter` or `status`
// which list of that page holds it; `parts` splits the comments by profile,
// the busiest first.
export const needsYouOf = overview => {
  const { publications, comments, reviews, connections } = overview || {};
  const waiting = publications?.waiting || {};
  const commentsItem = (key, field, filter) => ({
    key,
    tone: 'warning',
    page: 'comments',
    filter,
    count: comments?.[field] || 0,
    parts: partsOf(comments?.inboxes, field),
  });

  return [
    {
      key: 'FAILED_POSTS',
      tone: 'danger',
      page: 'posts',
      count: waiting.posts?.failed || 0,
    },
    {
      key: 'FAILED_STORIES',
      tone: 'danger',
      page: 'stories',
      count: waiting.stories?.failed || 0,
    },
    {
      key: 'RECONNECT',
      tone: 'danger',
      page: 'connections',
      count: (connections || []).filter(item => item.state === 'reconnect')
        .length,
    },
    commentsItem('COMMENTS_AWAITING', 'awaiting', 'awaiting'),
    commentsItem('COMMENTS_FOR_TEAM', 'for_team', 'needs_you'),
    commentsItem('COMMENTS_TO_APPROVE', 'to_approve', 'suggested'),
    {
      key: 'REVIEWS_AWAITING',
      tone: 'warning',
      page: 'reviews',
      status: 'awaiting',
      count: reviews?.awaiting || 0,
      negative: reviews?.negative_awaiting || 0,
    },
    {
      key: 'REVIEWS_SUGGESTED',
      tone: 'warning',
      page: 'reviews',
      status: 'suggested',
      count: reviews?.suggested || 0,
    },
  ].filter(item => item.count > 0);
};

const DAILY_BARS = 31;
const WEEK = 7;
const cents = value => Math.round(value * 100) / 100;

// Rows of one day each as the bars of a chart: one bar per day up to a month
// and, above that, one per week (seven days, counted back from the last day,
// so only the first bar may be shorter).
// series: [{ id, label, color, value: row => number }].
// Null when every bar would be empty. Otherwise:
//   weekly  whether a bar is a week
//   data    what the bar chart reads; in weeks, the box over a bar tells its days
//   rows    the same numbers for a table: { key, label, values, total }
//   peak    the bar with the most: { label, value }
export const timeChart = (rows, series, locale) => {
  const days = rows || [];
  const weekly = days.length > DAILY_BARS;
  const size = weekly ? WEEK : 1;
  const count = Math.ceil(days.length / size);
  const first = days.length - (count - 1) * size;
  const dayText = row =>
    formatReportDate(dayOf(row.date), locale, 'dayMonthNumeric');

  const bars = Array.from({ length: count }, (_, index) => {
    const from = index ? first + (index - 1) * size : 0;
    const bucket = days.slice(from, index ? from + size : first);
    const start = dayText(bucket[0]);
    const values = series.map(serie =>
      cents(bucket.reduce((sum, row) => sum + (serie.value(row) || 0), 0))
    );
    return {
      key: bucket[0].date,
      category: start,
      label: bucket.length > 1 ? `${start} – ${dayText(bucket.at(-1))}` : start,
      values,
      total: cents(values.reduce((sum, value) => sum + value, 0)),
    };
  });
  if (!bars.some(bar => bar.total)) return null;

  const peak = bars.reduce((best, bar) =>
    bar.total > best.total ? bar : best
  );
  return {
    weekly,
    data: {
      categories: bars.map(bar => bar.category),
      series: series.map(({ id, label, color }, index) => ({
        id,
        label,
        color,
        data: bars.map(bar =>
          weekly && !index
            ? { value: bar.values[index], description: bar.label }
            : bar.values[index]
        ),
      })),
    },
    rows: bars.map(({ key, label, values, total }) => ({
      key,
      label,
      values,
      total,
    })),
    peak: { label: peak.label, value: peak.total },
  };
};

export const HOUR_BLOCK = 3;
const BLOCKS = 24 / HOUR_BLOCK;

// [[weekday (0 is Sunday), hour, comments], ...] as the seven days by blocks
// of three hours, which fits a phone, with the busiest block.
export const hoursGrid = hours => {
  const grid = Array.from({ length: 7 }, () => Array(BLOCKS).fill(0));
  let total = 0;
  (hours || []).forEach(([weekday, hour, count]) => {
    const block = Math.floor(hour / HOUR_BLOCK);
    if (!grid[weekday] || grid[weekday][block] === undefined) return;
    grid[weekday][block] += count;
    total += count;
  });

  let peak = null;
  grid.forEach((row, weekday) =>
    row.forEach((count, block) => {
      if (count > (peak?.count || 0)) peak = { weekday, block, count };
    })
  );
  return { grid, total, peak };
};

// The name of a weekday (0 is Sunday) in the language of the interface.
// 1 January 2023 was a Sunday.
export const weekdayName = (weekday, locale, width = 'short') =>
  new Intl.DateTimeFormat(toIntlLocale(locale), { weekday: width }).format(
    new Date(2023, 0, 1 + weekday, 12)
  );

// The start of a text, on one line and cut at a word.
export const excerpt = (text, max = 90) => {
  const clean = (text || '').replace(/\s+/g, ' ').trim();
  if (clean.length <= max) return clean;
  const cut = clean.slice(0, max);
  const space = cut.lastIndexOf(' ');
  const kept = space > max / 2 ? cut.slice(0, space) : cut;
  return `${kept.replace(/[\s.,;:!?-]+$/, '')}…`;
};
