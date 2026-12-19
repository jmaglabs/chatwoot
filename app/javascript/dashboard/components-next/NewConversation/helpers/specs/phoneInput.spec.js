import {
  countryName,
  findContactByPhone,
  formatPhone,
  parsePhoneInput,
} from '../phoneInput';

describe('phoneInput', () => {
  describe('parsePhoneInput', () => {
    it.each([
      '(21) 90000-0000',
      '21900000000',
      '21 90000 0000',
      '(021) 90000-0000',
      '5521900000000',
      '55 21 90000-0000',
      '+55 21 90000-0000',
      '+55 (21) 90000\u20110000',
      '\u202a+55\u00a021\u00a090000-0000\u202c',
    ])('reads %s as the same Brazilian mobile', value => {
      expect(parsePhoneInput(value).e164).toBe('+5521900000000');
    });

    it.each([
      ['(21) 3000-0000', '+552130000000'],
      ['41 8000-0000', '+554180000000'],
      ['+351 912 345 678', '+351912345678'],
      ['+1 415 555 2671', '+14155552671'],
    ])('reads %s', (value, e164) => {
      expect(parsePhoneInput(value).e164).toBe(e164);
    });

    it.each([
      '90000-0000', // no area code
      '(21) 90000-00',
      '(20) 90000-0000', // area code that does not exist
      '(21) 80000-0000', // eleven digits that are not a mobile
      '+55 21 90000-000000',
      '351912345678', // another country without the "+"
      '+999 123 456',
    ])('does not accept %s', value => {
      expect(parsePhoneInput(value)).toMatchObject({ e164: null });
    });

    it.each(['', '+', 'Maria', 'maria@example.com', 'Loja 21'])(
      'leaves "%s" as text',
      value => {
        expect(parsePhoneInput(value)).toBeNull();
      }
    );
  });

  describe('a number of another country without the "+"', () => {
    it.each([
      ['34912345678', '+5534912345678', '+34912345678'],
      ['351912345678', null, '+351912345678'],
      ['14155552671', null, '+14155552671'],
    ])('reads %s both ways when both exist', (value, e164, foreignE164) => {
      expect(parsePhoneInput(value)).toMatchObject({ e164, foreignE164 });
    });

    it.each([
      '+34912345678', // the country is written
      '034912345678', // an area code with its zero is Brazilian
      '5521900000000',
      '21900000000',
      '2130000', // still being typed
    ])('has a single reading for %s', value => {
      expect(parsePhoneInput(value).foreignE164).toBeNull();
    });

    it('names the country', () => {
      expect(countryName('+34912345678', 'pt_BR')).toBe('Espanha');
      expect(countryName('+5534912345678', 'pt_BR')).toBe('Brasil');
      expect(countryName('', 'pt_BR')).toBe('');
    });
  });

  describe('formatPhone', () => {
    it.each([
      ['+5521900000000', '+55 21 90000-0000'],
      ['+552130000000', '+55 21 3000-0000'],
      ['+351912345678', '+351 912 345 678'],
      [undefined, ''],
    ])('formats %s', (phoneNumber, formatted) => {
      expect(formatPhone(phoneNumber)).toBe(formatted);
    });
  });

  describe('findContactByPhone', () => {
    const legacy = { id: 1, phoneNumber: '+552180000000' };
    const current = { id: 2, phoneNumber: '+5521980000000' };
    const landline = { id: 3, phoneNumber: '+552130000000' };

    it('finds the contact saved with or without the ninth digit', () => {
      expect(findContactByPhone([legacy], '+5521980000000')).toBe(legacy);
      expect(findContactByPhone([current], '+552180000000')).toBe(current);
    });

    it('prefers the exact number', () => {
      expect(findContactByPhone([legacy, current], '+5521980000000')).toBe(
        current
      );
    });

    it('does not mix a mobile with a landline', () => {
      expect(
        findContactByPhone([landline, { id: 4 }], '+5521930000000')
      ).toBeUndefined();
    });
  });
});
