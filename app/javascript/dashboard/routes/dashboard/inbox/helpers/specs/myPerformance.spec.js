import {
  DEFAULT_MY_PERFORMANCE_PERIOD,
  MY_PERFORMANCE_PERIODS,
  averageEmoji,
  formatAverage,
  formatRatingDate,
  ratingEmoji,
} from '../myPerformance';

describe('myPerformance helpers', () => {
  it('offers the periods of the charts, 7 days first shown', () => {
    expect(MY_PERFORMANCE_PERIODS).toEqual(['24h', '7d', '30d']);
    expect(DEFAULT_MY_PERFORMANCE_PERIOD).toBe('7d');
  });

  it('gives the emoji of each rating and of the average', () => {
    expect(ratingEmoji(5)).toBe('😍');
    expect(ratingEmoji('1')).toBe('😞');
    expect(ratingEmoji(9)).toBe('');
    expect(averageEmoji(3.7)).toBe('😀');
    expect(averageEmoji(null)).toBe('');
  });

  it('formats the average with one decimal in the language of the user', () => {
    expect(formatAverage(3.7, 'pt-BR')).toBe('3,7');
    expect(formatAverage(3.7, 'pt_BR')).toBe('3,7');
    expect(formatAverage(4, 'en')).toBe('4.0');
    expect(formatAverage(null, 'pt-BR')).toBeNull();
    expect(formatAverage('abc', 'pt-BR')).toBeNull();
  });

  it('formats the date of a rating as day and month', () => {
    const seconds = Date.UTC(2026, 11, 5, 12) / 1000;

    expect(formatRatingDate(seconds, 'pt-BR')).toMatch(/05.*dez/);
    expect(formatRatingDate(null, 'pt-BR')).toBe('');
  });
});
