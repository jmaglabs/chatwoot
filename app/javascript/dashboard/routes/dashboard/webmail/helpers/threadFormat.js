// Formatting helpers for mailbox rows and message cards. Timestamps from the
// API are unix seconds.

export const SNIPPET_LENGTH = 140;

const DAY_IN_MS = 24 * 60 * 60 * 1000;

export const toIntlLocale = locale => String(locale || 'en').replace('_', '-');

const toDate = timestamp => {
  if (!timestamp) return null;
  const date = new Date(Number(timestamp) * 1000);
  return Number.isNaN(date.getTime()) ? null : date;
};

const startOfDay = date =>
  new Date(date.getFullYear(), date.getMonth(), date.getDate());

const daysBetween = (date, now) =>
  Math.round((startOfDay(now) - startOfDay(date)) / DAY_IN_MS);

// "15 dez" in pt-BR and "Dec 15" in English: Intl adds words like " de " and
// abbreviation dots that the list does not need.
const formatShortDay = (date, locale, withYear) => {
  const parts = new Intl.DateTimeFormat(locale, {
    day: 'numeric',
    month: 'short',
    ...(withYear ? { year: 'numeric' } : {}),
  }).formatToParts(date);

  return parts
    .map(({ type, value }) => {
      if (type === 'month') return value.replace(/\.$/, '');
      if (type === 'literal') return /\p{L}/u.test(value) ? ' ' : value;
      return value;
    })
    .join('')
    .replace(/\s+/g, ' ')
    .trim();
};

export const formatListDate = (
  timestamp,
  { locale = 'en', now = new Date(), yesterdayLabel = 'Yesterday' } = {}
) => {
  const date = toDate(timestamp);
  if (!date) return '';

  const intlLocale = toIntlLocale(locale);
  const days = daysBetween(date, now);
  if (days <= 0) {
    return new Intl.DateTimeFormat(intlLocale, {
      hour: '2-digit',
      minute: '2-digit',
    }).format(date);
  }
  if (days === 1) return yesterdayLabel;

  return formatShortDay(
    date,
    intlLocale,
    date.getFullYear() !== now.getFullYear()
  );
};

export const formatFullDate = (timestamp, { locale = 'en' } = {}) => {
  const date = toDate(timestamp);
  if (!date) return '';
  return new Intl.DateTimeFormat(toIntlLocale(locale), {
    dateStyle: 'medium',
    timeStyle: 'short',
  }).format(date);
};

export const truncateSnippet = (text, length = SNIPPET_LENGTH) => {
  const clean = String(text || '')
    .replace(/\s+/g, ' ')
    .trim();
  if (clean.length <= length) return clean;
  return `${clean.slice(0, length - 1).trimEnd()}…`;
};

// Sent shows who the thread was sent to; every other folder shows the sender.
export const isRecipientView = folder => folder === 'sent';

// last_message_at is the date written on the newest email (its Date header);
// last_activity_at is when Chatwoot saved it, kept for older API answers.
export const threadTimestamp = (thread = {}, folder = null) => {
  if (isRecipientView(folder) && thread.last_outgoing_at) {
    return thread.last_outgoing_at;
  }
  return thread.last_message_at || thread.last_activity_at;
};

// Date of one message in unix seconds: the Date header of the email when it
// is valid and not later than the import, else the time Chatwoot saved it.
// Emails imported from an existing mailbox all share the import time.
export const messageTimestamp = (message = {}) => {
  const createdAt = Number(message.created_at) || null;
  const header = Date.parse(message.content_attributes?.email?.date || '');
  if (Number.isNaN(header)) return createdAt;
  const seconds = Math.floor(header / 1000);
  return createdAt && seconds > createdAt ? createdAt : seconds;
};

export const buildThreadRow = (
  thread = {},
  { folder = null, showInbox = false, locale = 'en', now, yesterdayLabel } = {}
) => {
  const contact = thread.contact || {};
  const timestamp = threadTimestamp(thread, folder);

  return {
    id: thread.id,
    inboxId: thread.inbox_id,
    inboxName: showInbox ? thread.inbox_name || '' : '',
    correspondentName: contact.name || contact.email || '',
    correspondentEmail: contact.email || '',
    avatarUrl: contact.thumbnail || '',
    isRecipient: isRecipientView(folder),
    subject: String(thread.subject || '').trim(),
    snippet: truncateSnippet(thread.snippet),
    unread: Boolean(thread.unread),
    starred: Boolean(thread.starred),
    labels: Array.isArray(thread.labels) ? thread.labels : [],
    hasAttachments: Boolean(thread.has_attachments),
    messagesCount: thread.messages_count || 0,
    date: formatListDate(timestamp, { locale, now, yesterdayLabel }),
    dateTitle: formatFullDate(timestamp, { locale }),
  };
};

// "1–25 de 128": numbers for the pagination label.
export const paginationRange = ({ page = 1, perPage = 25, total = 0 } = {}) => {
  if (!total) return { start: 0, end: 0, total: 0 };
  const start = (page - 1) * perPage + 1;
  return {
    start: Math.min(start, total),
    end: Math.min(page * perPage, total),
    total,
  };
};

export const lastPage = ({ perPage = 25, total = 0 } = {}) =>
  Math.max(1, Math.ceil(total / perPage));
