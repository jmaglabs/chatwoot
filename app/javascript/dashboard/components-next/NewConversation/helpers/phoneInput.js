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

// Shorter texts are a Brazilian number still being typed.
const FOREIGN_MIN_DIGITS = 10;

const isValidNumber = phoneNumber => {
  try {
    return parsePhoneNumber(phoneNumber).isValid();
  } catch {
    return false;
  }
};

const toE164 = (digits, isInternational) => {
  if (isInternational) {
    if (digits.startsWith(BRAZIL_CODE)) {
      return isBrazilNationalNumber(digits.slice(2)) ? `+${digits}` : null;
    }
    return isValidNumber(`+${digits}`) ? `+${digits}` : null;
  }
  if (isBrazilNationalNumber(digits)) return `+${BRAZIL_CODE}${digits}`;
  if (digits.startsWith(BRAZIL_CODE)) return toE164(digits, true);
  return null;
};

// "34912345678" is a mobile of Uberlândia and also a phone of Spain without the "+".
const toForeignE164 = digits =>
  digits.length >= FOREIGN_MIN_DIGITS &&
  !digits.startsWith(BRAZIL_CODE) &&
  isValidNumber(`+${digits}`)
    ? `+${digits}`
    : null;

/**
 * Reads what was typed or pasted as a phone number. Without a country code it is taken as a
 * Brazilian number; when it may also be a number of another country without the "+", that reading
 * comes in `foreignE164`, for the person to choose.
 * @returns {{ digits: string, e164: string|null, foreignE164: string|null }|null} null when the
 *   text is not a phone number; `e164` is null while the number is incomplete or invalid.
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
  const hasTrunkZero = digits !== typedDigits;
  return {
    digits,
    e164: toE164(digits, isInternational),
    foreignE164: isInternational || hasTrunkZero ? null : toForeignE164(digits),
  };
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

export const countryName = (phoneNumber, locale) => {
  try {
    return new Intl.DisplayNames([(locale || 'en').replace('_', '-')], {
      type: 'region',
    }).of(parsePhoneNumber(phoneNumber).country);
  } catch {
    return '';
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
