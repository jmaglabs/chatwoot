import { formatReportDate, toIntlLocale } from './reportDates';

describe('reportDates', () => {
  const date = new Date(2026, 11, 10, 13, 5);

  it('normalizes app locales for Intl', () => {
    expect(toIntlLocale('pt_BR')).toBe('pt-BR');
    expect(toIntlLocale(undefined)).toBe('en');
  });

  it('formats dates in Brazilian Portuguese', () => {
    expect(formatReportDate(date, 'pt_BR')).toBe('10/12/2026');
    expect(formatReportDate(date, 'pt_BR', 'shortDateTime')).toBe(
      '10/12/2026, 13:05'
    );
    expect(formatReportDate(date, 'pt_BR', 'dayMonth')).toBe('10 de dez.');
    expect(formatReportDate(date, 'pt_BR', 'dayMonthNumeric')).toBe('10/12');
    expect(formatReportDate(date, 'pt_BR', 'monthYear')).toBe('dez. de 2026');
  });

  it('never shows English month names in pt_BR', () => {
    expect(formatReportDate(date, 'pt_BR', 'mediumDateTime')).not.toMatch(
      /Dec/
    );
  });
});
