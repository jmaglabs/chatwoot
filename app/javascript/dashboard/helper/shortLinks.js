// What the screens of the short links repeat from the server (ShortLink), which
// is the one that decides: here it only spares a round trip and shows the
// person what will be kept.

export const MAX_TITLE = 120;
export const MAX_TAG = 100;
export const MAX_URL = 2048;
export const MAX_ENDING = 50;
// The largest limit of clicks a link takes.
export const MAX_CLICKS = 1000000000;

// The campaign tags (UTM) of a link, in the order of the form.
export const TAGS = [
  'utm_campaign',
  'utm_source',
  'utm_medium',
  'utm_term',
  'utm_content',
];

const ENDING = /^[a-z0-9][a-z0-9_-]{1,48}[a-z0-9]$/;
const ACCENTS = /[\u0300-\u036f]/g;

export const tidyEnding = text =>
  String(text ?? '')
    .trim()
    .toLowerCase();

// An ending chosen by the person: 3 to 50 characters. None is a valid choice,
// the server makes one up.
export const isEndingValid = text => {
  const ending = tidyEnding(text);
  return !ending || ENDING.test(ending);
};

// A campaign tag as it is kept: small letters, no accents, no spaces.
export const tidyTag = text =>
  String(text ?? '')
    .trim()
    .normalize('NFD')
    .replace(ACCENTS, '')
    .toLowerCase()
    .replace(/\s+/g, '-')
    .replace(/[^a-z0-9_.-]/g, '')
    .replace(/-{2,}/g, '-');

const pad = number => String(number).padStart(2, '0');

// Unix seconds as the value of an <input type="datetime-local">, in the time of
// the device of the person.
export const toLocalInput = seconds => {
  if (!seconds) return '';
  const date = new Date(seconds * 1000);
  const day = [date.getFullYear(), date.getMonth() + 1, date.getDate()];
  const time = [date.getHours(), date.getMinutes()];
  return `${day.map(pad).join('-')}T${time.map(pad).join(':')}`;
};

// The value of that field as the API takes it: ISO 8601, or nothing.
export const fromLocalInput = value => {
  const date = value ? new Date(value) : null;
  return date && !Number.isNaN(date.getTime()) ? date.toISOString() : '';
};

// The limit of clicks is typed in digits only. What else comes with a number
// that was pasted ("1.000") is left out as it arrives, in sight of the person.
export const onlyDigits = text => String(text ?? '').replace(/\D/g, '');

// The limit of clicks as the API takes it: a whole number from 1 to the largest
// one, nothing (null) for a field left blank, and NaN for what is neither.
export const readClickLimit = text => {
  const typed = String(text ?? '').trim();
  if (!typed) return null;
  if (!/^[0-9]{1,10}$/.test(typed)) return NaN;
  const limit = Number(typed);
  return limit >= 1 && limit <= MAX_CLICKS ? limit : NaN;
};

// The name a link goes by on the screens: the one the team gave, or its ending.
export const linkLabel = link => link?.title || link?.slug || '';

// An address as people read it, without the scheme. What is copied has it.
export const plainAddress = url =>
  String(url ?? '').replace(/^https?:\/\//i, '');

// Classes for the screens of the links. The text font draws an x between two
// digits as a multiplication sign ("2x1" reads "2×1"); here addresses and
// endings are read letter by letter. A field does not take it from its box.
export const EXACT_TEXT =
  '[font-variant-ligatures:no-contextual] [&_input]:[font-variant-ligatures:no-contextual]';
