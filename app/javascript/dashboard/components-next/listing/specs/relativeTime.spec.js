import { relativeTime } from '../relativeTime';

const now = Date.UTC(2026, 11, 18, 12);
const ago = seconds => relativeTime(now / 1000 - seconds, 'pt-BR', now);

describe('relativeTime', () => {
  it('says how long ago in the language of the person', () => {
    expect(ago(3 * 60 * 60)).toMatch(/^há 3 h/);
    expect(ago(2 * 24 * 60 * 60)).toBe('há 2 dias');
    expect(relativeTime(now / 1000 - 180, 'en', now)).toBe('3 min. ago');
  });

  it('says "now" for the last minute and for a clock that is ahead', () => {
    expect(ago(20)).toBe('agora');
    expect(ago(-90)).toBe('agora');
  });
});
