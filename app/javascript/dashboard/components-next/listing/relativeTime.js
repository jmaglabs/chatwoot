const UNITS = [
  ['year', 365 * 24 * 60 * 60],
  ['month', 30 * 24 * 60 * 60],
  ['day', 24 * 60 * 60],
  ['hour', 60 * 60],
  ['minute', 60],
];

/**
 * How long ago, short and in the language of the person: "há 3 h", "3 hr. ago".
 *
 * @param {number} time - Unix seconds.
 * @param {string} locale - Tag that the Intl APIs accept.
 * @param {number} [now] - Current time in milliseconds.
 * @param {Object} [options]
 * @param {'short'|'long'} [options.style] - "há 3 h" or "há 3 horas".
 */
export const relativeTime = (
  time,
  locale,
  now = Date.now(),
  { style = 'short' } = {}
) => {
  const elapsed = Math.max(now / 1000 - time, 0);
  const [unit, seconds] = UNITS.find(([, size]) => elapsed >= size) || [
    'second',
    1,
  ];
  const amount = unit === 'second' ? 0 : Math.floor(elapsed / seconds);
  return new Intl.RelativeTimeFormat(locale, {
    style,
    numeric: amount ? 'always' : 'auto',
  }).format(-amount, unit);
};
