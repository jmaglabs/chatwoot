import { formatMessageTimestamp } from '../useMessageTimestamp';

// Local time, so the test reads the same in any time zone.
const at = (...args) => Math.floor(new Date(...args).getTime() / 1000);
const now = new Date(2026, 11, 20, 12, 0);

describe('formatMessageTimestamp', () => {
  it('keeps the English look', () => {
    expect(
      formatMessageTimestamp(at(2026, 11, 20, 0, 1), { locale: 'en', now })
    ).toBe('Dec 20, 12:01 AM');
  });

  it('uses Portuguese month names and the 24-hour clock', () => {
    expect(
      formatMessageTimestamp(at(2026, 11, 20, 0, 1), { locale: 'pt-BR', now })
    ).toBe('20 de dez., 00:01');
  });

  it('adds the year for another year', () => {
    expect(
      formatMessageTimestamp(at(2025, 2, 5, 9, 5), { locale: 'pt-BR', now })
    ).toBe('5 de mar. de 2025, 09:05');
    expect(
      formatMessageTimestamp(at(2025, 2, 5, 9, 5), { locale: 'en', now })
    ).toBe('Mar 5, 2025, 9:05 AM');
  });

  it('can always show the year', () => {
    expect(
      formatMessageTimestamp(at(2026, 11, 20, 14, 30), {
        locale: 'pt-BR',
        now,
        alwaysYear: true,
      })
    ).toBe('20 de dez. de 2026, 14:30');
  });

  it('is empty without a time', () => {
    expect(formatMessageTimestamp(null)).toBe('');
  });
});
