// Recipient helpers for replies and forwards in the mailbox read view.

const MESSAGE_TYPE_INCOMING = 0;
const ADDRESS_IN_BRACKETS = /<([^<>\s]+@[^<>\s]+)>/;
// Chatwoot's own reply-to addresses (reply+<conversation uuid>@domain).
const REPLY_UUID_ADDRESS =
  /^reply\+[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}@/i;

export const REPLY_MODES = {
  REPLY: 'reply',
  REPLY_ALL: 'reply_all',
  FORWARD: 'forward',
};

const normalizeEmail = email =>
  String(email || '')
    .trim()
    .toLowerCase();

// Accepts arrays, comma/semicolon separated strings and "Name <email>".
export const parseEmailList = value => {
  let items = [];
  if (Array.isArray(value)) items = value;
  else if (value) items = String(value).split(/[,;]/);

  return items
    .map(item => {
      const text = String(item || '').trim();
      const match = text.match(ADDRESS_IN_BRACKETS);
      return match ? match[1] : text;
    })
    .filter(Boolean);
};

// Removes duplicates (case-insensitive), every address in `exclude` and
// Chatwoot reply addresses, keeping the first spelling of each address.
export const dedupeEmails = (emails = [], exclude = []) => {
  const seen = new Set(parseEmailList(exclude).map(normalizeEmail));
  return parseEmailList(emails).filter(email => {
    const key = normalizeEmail(email);
    if (!key || seen.has(key) || REPLY_UUID_ADDRESS.test(key)) return false;
    seen.add(key);
    return true;
  });
};

const firstPresent = (...lists) =>
  lists.map(parseEmailList).find(list => list.length) || [];

export const buildReplyRecipients = ({
  mode = REPLY_MODES.REPLY,
  message = {},
  ownEmails = [],
  contactEmail = '',
} = {}) => {
  const empty = { to: [], cc: [], bcc: [] };
  if (mode === REPLY_MODES.FORWARD || !message) return empty;

  const attributes = message.content_attributes || {};
  const email = attributes.email || {};
  // Our inbox address and its forwarding address never receive the reply.
  const ownAddresses = parseEmailList(ownEmails);
  const isIncoming = message.message_type === MESSAGE_TYPE_INCOMING;

  // Incoming: answer whoever wrote (reply-to is already applied to `from`).
  // Outgoing: answer the people our own message went to.
  const primary = isIncoming
    ? firstPresent(email.from, message.sender?.email, contactEmail)
    : firstPresent(attributes.to_emails, email.to, contactEmail);

  if (mode !== REPLY_MODES.REPLY_ALL) {
    const to = dedupeEmails(primary, ownAddresses);
    return {
      ...empty,
      to: to.length ? to : dedupeEmails([contactEmail], ownAddresses),
    };
  }

  const otherTo = isIncoming ? parseEmailList(email.to) : [];
  const originalCc = firstPresent(attributes.cc_emails, email.cc);
  const to = dedupeEmails([...primary, ...otherTo], ownAddresses);

  return {
    to: to.length ? to : dedupeEmails([contactEmail], ownAddresses),
    cc: dedupeEmails(originalCc, [...ownAddresses, ...to]),
    bcc: [],
  };
};

// The message a bottom "Responder" button answers: the latest message that
// is not an internal note.
export const findReplyTarget = (messages = []) =>
  [...messages].reverse().find(message => !message.private) || null;
