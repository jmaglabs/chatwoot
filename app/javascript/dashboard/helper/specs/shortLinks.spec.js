import {
  fromLocalInput,
  isEndingValid,
  linkLabel,
  plainAddress,
  tidyEnding,
  tidyTag,
  toLocalInput,
} from '../shortLinks';

describe('short links helper', () => {
  describe('tidyEnding', () => {
    it('trims and uses small letters, as the server does', () => {
      expect(tidyEnding('  Promo-Inverno ')).toBe('promo-inverno');
      expect(tidyEnding(null)).toBe('');
    });
  });

  describe('isEndingValid', () => {
    it('accepts 3 to 50 letters, numbers, hyphens and underscores', () => {
      expect(isEndingValid('abc')).toBe(true);
      expect(isEndingValid('Promo_2027-a')).toBe(true);
      expect(isEndingValid('a'.repeat(50))).toBe(true);
    });

    it('accepts no ending: the server makes one up', () => {
      expect(isEndingValid('')).toBe(true);
      expect(isEndingValid('   ')).toBe(true);
    });

    it('refuses what the server refuses', () => {
      expect(isEndingValid('ab')).toBe(false);
      expect(isEndingValid('a'.repeat(51))).toBe(false);
      expect(isEndingValid('-abc')).toBe(false);
      expect(isEndingValid('abc_')).toBe(false);
      expect(isEndingValid('promoção')).toBe(false);
      expect(isEndingValid('a b c')).toBe(false);
      expect(isEndingValid('a/b')).toBe(false);
    });
  });

  describe('tidyTag', () => {
    it('leaves small letters, without accents or spaces', () => {
      expect(tidyTag('  Promoção de Inverno ')).toBe('promocao-de-inverno');
      expect(tidyTag('Instagram')).toBe('instagram');
      expect(tidyTag('a  -  b')).toBe('a-b');
      expect(tidyTag('e-mail_2027.v2')).toBe('e-mail_2027.v2');
    });

    it('drops what an address does not take', () => {
      expect(tidyTag('50% off!')).toBe('50-off');
      expect(tidyTag('a&b=c')).toBe('abc');
      expect(tidyTag(undefined)).toBe('');
    });
  });

  describe('the validity field', () => {
    it('shows the date in the time of the device', () => {
      const date = new Date(2027, 2, 5, 9, 7);

      expect(toLocalInput(date.getTime() / 1000)).toBe('2027-03-05T09:07');
      expect(toLocalInput(null)).toBe('');
      expect(toLocalInput(0)).toBe('');
    });

    it('sends the date as ISO 8601, or nothing', () => {
      const date = new Date(2027, 2, 5, 9, 7);

      expect(fromLocalInput('2027-03-05T09:07')).toBe(date.toISOString());
      expect(fromLocalInput('')).toBe('');
      expect(fromLocalInput('not a date')).toBe('');
    });

    it('goes and comes back to the same minute', () => {
      const seconds = new Date(2027, 11, 31, 23, 59).getTime() / 1000;

      expect(Date.parse(fromLocalInput(toLocalInput(seconds))) / 1000).toBe(
        seconds
      );
    });
  });

  describe('linkLabel', () => {
    it('is the name the team gave, or the ending', () => {
      expect(linkLabel({ title: 'Promoção', slug: 'promo' })).toBe('Promoção');
      expect(linkLabel({ title: null, slug: 'promo' })).toBe('promo');
      expect(linkLabel(null)).toBe('');
    });
  });

  describe('plainAddress', () => {
    it('leaves the scheme out', () => {
      expect(plainAddress('https://l.example.com/promo')).toBe(
        'l.example.com/promo'
      );
      expect(plainAddress('http://localhost:3100/abc')).toBe(
        'localhost:3100/abc'
      );
      expect(plainAddress(undefined)).toBe('');
    });
  });
});
