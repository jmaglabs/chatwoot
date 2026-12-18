import {
  conversionPercent,
  periodParams,
  platformIcon,
  safeLink,
} from '../helpers';

describe('ads helpers', () => {
  it('sends the period only when it is limited', () => {
    expect(periodParams(30)).toEqual({ days: 30 });
    expect(periodParams(0)).toEqual({});
  });

  it('picks the network icon', () => {
    expect(platformIcon('instagram')).toBe('i-ri-instagram-fill');
    expect(platformIcon('facebook')).toBe('i-ri-facebook-circle-fill');
    expect(platformIcon('google')).toBe('i-ri-google-fill');
    expect(platformIcon(null)).toBe('i-ri-facebook-circle-fill');
  });

  it('rounds the share of people that became a sale', () => {
    expect(conversionPercent({ contacts: 3, won: 1 })).toBe(33);
    expect(conversionPercent({ contacts: 0, won: 0 })).toBe(0);
    expect(conversionPercent(null)).toBe(0);
  });

  it('only keeps web links', () => {
    expect(safeLink('https://example.com/ad/1')).toBe(
      'https://example.com/ad/1'
    );
    expect(safeLink('ftp://example.com/ad')).toBeNull();
    expect(safeLink('not a link')).toBeNull();
    expect(safeLink(null)).toBeNull();
  });
});
