import {
  clockIn,
  dayIn,
  formatDay,
  isMonth,
  moveMonth,
  weeksOf,
} from '../calendar';

describe('calendar', () => {
  it('finds the day in the timezone of the account', () => {
    const time = Date.UTC(2026, 11, 29, 2) / 1000;
    expect(dayIn(time, 'America/Sao_Paulo')).toBe('2026-12-28');
    expect(dayIn(time, 'UTC')).toBe('2026-12-29');
  });

  it('gives the time of the account for a date field', () => {
    const time = Date.UTC(2026, 11, 29, 2, 5) / 1000;
    expect(clockIn(time, 'America/Sao_Paulo')).toBe('2026-12-28T23:05');
    // Midnight is 00, not 24.
    expect(clockIn(time - 300, 'Asia/Tokyo')).toBe('2026-12-29T11:00');
    expect(clockIn(Date.UTC(2026, 11, 29) / 1000, 'UTC')).toBe(
      '2026-12-29T00:00'
    );
  });

  it('moves over the end of the year', () => {
    expect(moveMonth('2026-12', 1)).toBe('2027-01');
    expect(moveMonth('2026-01', -1)).toBe('2025-12');
  });

  it('shows whole weeks from Sunday to Saturday', () => {
    const weeks = weeksOf('2026-12');
    expect(weeks).toHaveLength(5);
    expect(weeks[0][0]).toEqual({ day: '2026-11-29', isInMonth: false });
    expect(weeks[0][2]).toEqual({ day: '2026-12-01', isInMonth: true });
    expect(weeks[4][6]).toEqual({ day: '2027-01-02', isInMonth: false });
    // Four exact weeks, and the longest month.
    expect(weeksOf('2026-02')).toHaveLength(4);
    expect(weeksOf('2026-08')).toHaveLength(6);
  });

  it('knows a month', () => {
    expect(isMonth('2026-12')).toBe(true);
    ['2026-13', '2026-1', 'x', '', undefined].forEach(text =>
      expect(isMonth(text)).toBe(false)
    );
  });

  it('writes the day in the language, without moving it', () => {
    expect(formatDay('2026-12-01', 'pt-BR', { day: 'numeric' })).toBe('1');
  });
});
