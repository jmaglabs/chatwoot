import { parsePhoneNumber } from 'libphonenumber-js';

const BRAZIL_CODE = '55';
const BRAZIL_AREA_CODES =
  /^(1[1-9]|2[12478]|3[1-578]|4[1-9]|5[1345]|6[1-9]|7[134579]|8[1-9]|9[1-9])/;
// Area code, then a mobile with the ninth digit, or an old mobile or a landline with eight digits.
const BRAZIL_NATIONAL_NUMBER = /^\d{2}(9\d{8}|[2-9]\d{7})$/;

// A number copied from WhatsApp or a web page can bring invisible direction marks with it.
const INVISIBLE_MARKS = /[\u200b-\u200f\u202a-\u202e\u2060-\u2069\ufeff]/g;
const PHONE_TEXT = /^\+?[\d\s().\-\u2010-\u2015]*\d[\d\s().\-\u2010-\u2015]*$/;

const isBrazilNationalNumber = digits =>
  BRAZIL_AREA_CODES.test(digits) && BRAZIL_NATIONAL_NUMBER.test(digits);

const toE164 = (digits, isInternational) => {
  if (isInternational) {
    if (digits.startsWith(BRAZIL_CODE)) {
      return isBrazilNationalNumber(digits.slice(2)) ? `+${digits}` : null;
    }
    try {
      return parsePhoneNumber(`+${digits}`).isValid() ? `+${digits}` : null;
    } catch {
      return null;
    }
  }
  if (isBrazilNationalNumber(digits)) return `+${BRAZIL_CODE}${digits}`;
  if (digits.startsWith(BRAZIL_CODE)) return toE164(digits, true);
  return null;
};

/**
 * Reads what was typed or pasted as a phone number. Without a country code it is taken as a
 * Brazilian number; any other country needs the "+".
 * @returns {{ digits: string, e164: string|null }|null} null when the text is not a phone number;
 *   `e164` is null while the number is incomplete or invalid.
 */
export const parsePhoneInput = value => {
  const text = (value || '').replace(INVISIBLE_MARKS, '').trim();
  if (!PHONE_TEXT.test(text)) return null;

  const isInternational = text.startsWith('+');
  const typedDigits = text.replace(/\D/g, '');
  // People write the area code with a leading zero: (021) 90000-0000
  const digits = isInternational
    ? typedDigits
    : typedDigits.replace(/^0(?=[1-9])/, '');
  return { digits, e164: toE164(digits, isInternational) };
};

export const formatPhone = phoneNumber => {
  const brazil = phoneNumber?.match(/^\+55(\d{2})(\d{4,5})(\d{4})$/);
  if (brazil) return `+55 ${brazil[1]} ${brazil[2]}-${brazil[3]}`;
  try {
    return parsePhoneNumber(phoneNumber).formatInternational();
  } catch {
    return phoneNumber || '';
  }
};

// Brazilian mobiles may be saved with or without the ninth digit.
const withoutNinthDigit = phoneNumber =>
  phoneNumber?.replace(/^(\+55\d{2})9([6-9]\d{7})$/, '$1$2');

export const findContactByPhone = (contacts, phoneNumber) =>
  contacts.find(contact => contact.phoneNumber === phoneNumber) ||
  contacts.find(
    contact =>
      withoutNinthDigit(contact.phoneNumber) === withoutNinthDigit(phoneNumber)
  );
