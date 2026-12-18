import {
  barWidth,
  isMonth,
  monthLabel,
  monthOf,
  parseCount,
  progressLevel,
  shiftMonth,
} from '../helpers';

describe('goals helpers', () => {
  it('moves between months across the year', () => {
    expect(monthOf(new Date(2026, 11, 18))).toBe('2026-12');
    expect(shiftMonth('2026-12', 1)).toBe('2027-01');
    expect(shiftMonth('2026-01', -1)).toBe('2025-12');
    expect(isMonth('2026-12')).toBe(true);
    expect(isMonth('2026-13')).toBe(false);
  });

  it('names the month in the user language', () => {
    expect(monthLabel('2026-12', 'pt_BR')).toBe('dezembro de 2026');
    expect(monthLabel('2026-12', 'en')).toBe('December 2026');
  });

  it('keeps the bar inside 0-100 and marks a reached goal', () => {
    expect(barWidth(150)).toBe(100);
    expect(barWidth(-5)).toBe(0);
    expect(barWidth(42)).toBe(42);
    expect(progressLevel(100)).toBe('done');
    expect(progressLevel(99)).toBe('ongoing');
    expect(progressLevel(null)).toBe('none');
  });

  it('accepts only whole counts above zero', () => {
    expect(parseCount(' 12 ')).toBe(12);
    expect(parseCount('0')).toBeNaN();
    expect(parseCount('1,5')).toBeNaN();
    expect(parseCount('')).toBeNaN();
  });
});
