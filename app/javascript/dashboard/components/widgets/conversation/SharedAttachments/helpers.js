import { INBOX_TYPES } from 'dashboard/helper/inbox';
import { isWhatsappWebProvider } from 'shared/constants/whatsappWeb';

export const MAX_CONTACTS = 10;
export const NAME_MAX = 100;
export const ADDRESS_MAX = 255;
// Above this the device only knows the neighborhood, so the agent is warned.
export const APPROXIMATE_FROM_METERS = 200;

const SHORT_LINK_HOSTS = ['maps.app.goo.gl', 'goo.gl'];
const COORDINATE_PARAMS = ['q', 'query', 'll', 'destination', 'daddr'];
const NUMBER = '[-+−]?\\d{1,3}(?:[.,]\\d+)?';
const PAIR = new RegExp(`^(${NUMBER})\\s*[,;\\s]\\s*(${NUMBER})$`);
// 23°33'01.8"S 46°37'59.9"W. In Portuguese, west is O and east is L.
const DEGREES =
  '(\\d{1,3}(?:[.,]\\d+)?)\\s*°\\s*(?:(\\d{1,2}(?:[.,]\\d+)?)\\s*[\'′’]\\s*)?(?:(\\d{1,2}(?:[.,]\\d+)?)\\s*["″”]\\s*)?';
const DEGREES_PAIR = new RegExp(
  `^${DEGREES}([NS])[\\s,;]*${DEGREES}([EWLO])$`,
  'i'
);

const toNumber = text => Number(text.replace('−', '-').replace(',', '.'));

const position = (latitude, longitude) =>
  Math.abs(latitude) <= 90 && Math.abs(longitude) <= 180
    ? { latitude, longitude }
    : { error: 'OUT_OF_RANGE' };

const fromDegrees = ([degrees, minutes, seconds, side]) => {
  const value =
    toNumber(degrees) +
    toNumber(minutes || '0') / 60 +
    toNumber(seconds || '0') / 3600;
  const signed = /[SWO]/i.test(side) ? -value : value;
  return Number(signed.toFixed(7));
};

const parsePair = text => {
  const plain = text.trim().replace(/^\((.*)\)$/, '$1');
  const pair = plain.match(PAIR);
  if (pair) return position(toNumber(pair[1]), toNumber(pair[2]));

  const degrees = plain.match(DEGREES_PAIR);
  if (!degrees) return null;
  return position(
    fromDegrees(degrees.slice(1, 5)),
    fromDegrees(degrees.slice(5, 9))
  );
};

const decode = text => {
  try {
    return decodeURIComponent(text.replace(/\+/g, ' '));
  } catch {
    return text;
  }
};

const toUrl = text => {
  const withScheme = /^(www\.|maps\.|goo\.gl|google\.)/i.test(text)
    ? `https://${text}`
    : text;
  if (!/^https?:\/\//i.test(withScheme)) return null;
  try {
    return new URL(withScheme);
  } catch {
    return null;
  }
};

const parseUrl = url => {
  // The pin of the place; "@" is only the middle of the screen.
  const pin = url.href.match(/!3d(-?\d+(?:\.\d+)?)!4d(-?\d+(?:\.\d+)?)/);
  if (pin) return position(Number(pin[1]), Number(pin[2]));

  const segments = url.pathname.split('/').map(decode);
  const texts = [
    ...COORDINATE_PARAMS.map(name => url.searchParams.get(name)),
    ...segments,
  ];
  const pair = texts
    .map(text => text && parsePair(text.replace(/^loc:/, '')))
    .find(Boolean);
  if (pair) return pair;

  const center = url.href.match(/@(-?\d+(?:\.\d+)?),(-?\d+(?:\.\d+)?)/);
  return center ? position(Number(center[1]), Number(center[2])) : null;
};

// Name of the place in a link such as /maps/place/Mercado+Municipal/@...
const placeName = url => {
  const name = decode(url.pathname.match(/\/place\/([^/@]+)/)?.[1] || '');
  return parsePair(name) ? '' : name.trim().slice(0, NAME_MAX);
};

/**
 * Reads what the agent pasted: coordinates or a map link.
 * Returns { latitude, longitude, name? }, { shortLink } for a link that has to be
 * opened by the server first, { error } or null when the text is empty.
 */
export const parseMapInput = text => {
  const input = (text || '').trim();
  if (!input) return null;

  const url = toUrl(input);
  if (!url) return parsePair(input) || { error: 'NOT_FOUND' };
  if (SHORT_LINK_HOSTS.includes(url.hostname)) {
    url.protocol = 'https:';
    return { shortLink: url.href };
  }

  const found = parseUrl(url);
  if (!found) return { error: 'LINK_WITHOUT_COORDINATES' };
  return found.error ? found : { ...found, name: placeName(url) };
};

export const formatCoordinates = ({ latitude, longitude }) =>
  [latitude, longitude].map(value => Number(value.toFixed(6))).join(', ');

export const mapUrl = ({ latitude, longitude }) =>
  `https://maps.google.com/?q=${latitude},${longitude}`;

const BOTH = ['location', 'contact'];

// What the channel of the inbox sends as a native message. Same list as
// SharedAttachments.kinds_for on the server.
export const shareKindsFor = inbox => {
  const { channel_type: type, provider, medium } = inbox || {};
  if (type === INBOX_TYPES.WHATSAPP) {
    return provider === 'whatsapp_cloud' || isWhatsappWebProvider(provider)
      ? BOTH
      : [];
  }
  if (type === INBOX_TYPES.TELEGRAM) return BOTH;
  const onlyLocation =
    type === INBOX_TYPES.LINE ||
    (type === INBOX_TYPES.TWILIO && medium === 'whatsapp');
  return onlyLocation ? ['location'] : [];
};

// The app answers with "error"; a refused record (such as a blocked contact)
// answers 422 with "message".
export const sendErrorMessage = error => {
  const { status, data } = error?.response || {};
  return data?.error || (status === 422 && data?.message) || '';
};
