import { formatReportPercent, shareOf } from './reportNumbers';

describe('reportNumbers', () => {
  it('formats rates in the interface language', () => {
    expect(formatReportPercent(66.7, 'pt_BR')).toBe('66,7%');
    expect(formatReportPercent(50, 'en')).toBe('50%');
    expect(formatReportPercent('12.5', 'en')).toBe('12.5%');
  });

  it('has no rate without a value', () => {
    expect(formatReportPercent(null, 'pt_BR')).toBeNull();
    expect(formatReportPercent(undefined, 'pt_BR')).toBeNull();
    expect(formatReportPercent('abc', 'pt_BR')).toBeNull();
  });

  it('computes the share of a total', () => {
    expect(shareOf(2, 3)).toBe(66.7);
    expect(shareOf(0, 4)).toBe(0);
    expect(shareOf(1, 0)).toBeNull();
  });
});
