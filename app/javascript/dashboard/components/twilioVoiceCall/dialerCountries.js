import parsePhoneNumber, {
  getCountryCallingCode,
  getExampleNumber,
} from 'libphonenumber-js';
import examples from 'libphonenumber-js/mobile/examples';
import countries from 'shared/constants/countries.js';

// Countries of the Discador: flag, name in the language of the screen and
// dial code. The number is typed without the code; the call goes to
// code + number in the international format (E.164).
export const DEFAULT_COUNTRY = 'BR';

// Codes that several countries share: the one that owns the code comes first.
const MAIN_COUNTRY_OF_CODE = {
  1: 'US',
  7: 'RU',
  39: 'IT',
  44: 'GB',
  47: 'NO',
  61: 'AU',
  212: 'MA',
  262: 'RE',
  358: 'FI',
  590: 'GP',
};

const onlyDigits = value => String(value || '').replace(/\D/g, '');

export const countryById = id => countries.find(country => country.id === id);

// The real calling code of the country. The shared list writes some with the
// area code inside (Dominican Republic "+1849", Kazakhstan "+77", Cayman
// "+345"); the phone rules (libphonenumber) know the code alone ("1", "7").
export const dialDigitsOf = id => {
  try {
    return getCountryCallingCode(id);
  } catch {
    return onlyDigits(countryById(id)?.dial_code);
  }
};

// "pt_BR" (vue-i18n) → "pt-BR" (Intl); an unknown one falls back to English.
const intlLocale = locale => {
  const tag = String(locale || 'en').replace('_', '-');
  try {
    return Intl.getCanonicalLocales(tag)[0];
  } catch {
    return 'en';
  }
};

const regionNames = locale => {
  try {
    return new Intl.DisplayNames([locale], { type: 'region' });
  } catch {
    return null;
  }
};

// The list of the select, sorted by the name the person reads.
export const countryOptions = screenLocale => {
  const locale = intlLocale(screenLocale);
  const names = regionNames(locale);
  const nameOf = ({ id, name }) => {
    const shown = names?.of(id);
    return shown && shown !== id ? shown : name;
  };
  return countries
    .map(country => ({
      id: country.id,
      emoji: country.emoji,
      dialCode: `+${dialDigitsOf(country.id)}`,
      name: nameOf(country),
    }))
    .sort((a, b) => a.name.localeCompare(b.name, locale));
};

const parse = (value, countryId) => {
  try {
    return parsePhoneNumber(value, countryId) || null;
  } catch {
    return null;
  }
};

// The country of a full number (+...), or of the longest dial code it starts with.
const countryOfCode = digits => {
  const owners = countries.filter(country =>
    digits.startsWith(dialDigitsOf(country.id))
  );
  if (!owners.length) return null;
  const longest = Math.max(
    ...owners.map(country => dialDigitsOf(country.id).length)
  );
  const code = digits.slice(0, longest);
  return (
    countryById(MAIN_COUNTRY_OF_CODE[code]) ||
    owners.find(country => dialDigitsOf(country.id) === code)
  );
};

// "+55 (11) 97777-6666" → { countryId: 'BR', national: '11977776666' }.
export const splitInternational = value => {
  const digits = onlyDigits(value);
  if (!digits) return null;
  const parsed = parse(`+${digits}`);
  const country =
    (parsed?.country && countryById(parsed.country)) || countryOfCode(digits);
  if (!country) return null;
  // The phone rules know where the code ends: "+1 809…" (Dominican Republic)
  // keeps its 809, "+7 771…" (Kazakhstan) its 771.
  const national =
    parsed?.nationalNumber || digits.slice(dialDigitsOf(country.id).length);
  return { countryId: country.id, national };
};

// The number to call. The country's own rules apply: the trunk 0 of
// "07911 123456" (UK) goes away, and a Brazilian number typed with 55 in
// front is not called as +55 55.
export const fullNumber = (national, countryId) => {
  const digits = onlyDigits(national);
  if (!digits) return '';
  return (
    parse(digits, countryId)?.number || `+${dialDigitsOf(countryId)}${digits}`
  );
};

// A number without + that matches the country, as the country writes it.
export const nationalOf = (value, countryId) => {
  const parsed = parse(onlyDigits(value), countryId);
  return parsed?.isValid() ? parsed.nationalNumber : onlyDigits(value);
};

export const countryOfNumber = value => {
  const digits = onlyDigits(value);
  return digits ? splitInternational(digits)?.countryId || null : null;
};

export const exampleNumber = countryId => {
  try {
    return getExampleNumber(countryId, examples)?.nationalNumber || '';
  } catch {
    return '';
  }
};
