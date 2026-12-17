import { formatReportDuration, secondsSince } from './reportDurations';

const t = (key, values = {}) =>
  `${key.split('.').pop()}:${Object.values(values).join(',')}`;

describe('formatReportDuration', () => {
  it('shows a dash without a value', () => {
    expect(formatReportDuration(null, t)).toBe('EMPTY:');
    expect(formatReportDuration(undefined, t)).toBe('EMPTY:');
    expect(formatReportDuration('abc', t)).toBe('EMPTY:');
  });

  it('picks the largest units that matter', () => {
    expect(formatReportDuration(0, t)).toBe('SECONDS:0');
    expect(formatReportDuration(45.4, t)).toBe('SECONDS:45');
    expect(formatReportDuration(600, t)).toBe('MINUTES:10');
    expect(formatReportDuration(3600, t)).toBe('HOURS:1');
    expect(formatReportDuration(7500, t)).toBe('HOURS_MINUTES:2,5');
    expect(formatReportDuration(86400 * 2, t)).toBe('DAYS:2');
    expect(formatReportDuration(86400 * 3 + 3600 * 4, t)).toBe(
      'DAYS_HOURS:3,4'
    );
  });
});

describe('secondsSince', () => {
  it('counts from an ISO date and never goes negative', () => {
    const now = Date.parse('2026-12-17T12:00:00Z');
    expect(secondsSince('2026-12-17T11:00:00Z', now)).toBe(3600);
    expect(secondsSince('2026-12-17T13:00:00Z', now)).toBe(0);
    expect(secondsSince(null, now)).toBeNull();
    expect(secondsSince('nope', now)).toBeNull();
  });
});
