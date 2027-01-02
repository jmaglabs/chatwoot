// Last IMAP sync of an email account, as sent by the accounts API in
// account.sync: { last_success_at, last_error_at, error, failing_since,
// next_attempt_at } (unix seconds and a reason code written by
// Webmail::SyncStatus). The error comes only for failures that keep coming.
import { toIntlLocale } from './threadFormat';

export const SYNC_REASONS = [
  'auth',
  'reauthorization',
  'connection',
  'timeout',
  'ssl',
  'server',
  'unknown',
];

const MINUTE = 60;
const HOUR = 60 * MINUTE;
const DAY = 24 * HOUR;

export const syncReasonKey = code =>
  `WEBMAIL.SYNC.REASONS.${(SYNC_REASONS.includes(code) ? code : 'unknown').toUpperCase()}`;

const toDate = seconds => {
  const value = Number(seconds);
  return value ? new Date(value * 1000) : null;
};

// "há 5 min." in pt-BR, "5 min. ago" in English; under a minute: justNow.
export const formatSyncAgo = (
  seconds,
  { locale = 'en', now = new Date(), justNow = '' } = {}
) => {
  const date = toDate(seconds);
  if (!date) return '';
  const elapsed = Math.max(0, Math.floor((now - date) / 1000));
  if (elapsed < MINUTE) return justNow;

  const format = new Intl.RelativeTimeFormat(toIntlLocale(locale), {
    style: 'short',
  });
  if (elapsed < HOUR)
    return format.format(-Math.floor(elapsed / MINUTE), 'minute');
  if (elapsed < DAY) return format.format(-Math.floor(elapsed / HOUR), 'hour');
  return format.format(-Math.floor(elapsed / DAY), 'day');
};

const isSameDay = (date, now) =>
  date.getFullYear() === now.getFullYear() &&
  date.getMonth() === now.getMonth() &&
  date.getDate() === now.getDate();

// "14:32" today, "15 de dez., 21:40" on other days.
export const formatSyncTime = (
  seconds,
  { locale = 'en', now = new Date() } = {}
) => {
  const date = toDate(seconds);
  if (!date) return '';
  const time = { hour: '2-digit', minute: '2-digit' };
  const options = isSameDay(date, now)
    ? time
    : { day: 'numeric', month: 'short', ...time };
  return new Intl.DateTimeFormat(toIntlLocale(locale), options).format(date);
};

// Unix seconds of the next attempt of a failing sync, while it is still to come.
export const syncNextAttempt = (sync, now = new Date()) => {
  const date = toDate(sync?.next_attempt_at);
  return date && date > now ? Number(sync.next_attempt_at) : null;
};

// Reason code of the email fetch that keeps failing, as the inboxes API sends
// to the administrators in inbox.imap_sync_error. The code of a channel that
// waits for a new sign in can outlive the reconnection for a minute, so the
// inbox itself has to confirm it.
export const inboxSyncProblem = inbox => {
  const code = inbox?.imap_sync_error;
  if (!code) return '';
  if (code === 'reauthorization' && !inbox.reauthorization_required) return '';
  return code;
};

// Accounts that report a sync (IMAP accounts), in the order received.
export const syncedAccounts = (accounts = []) =>
  accounts.filter(account => account?.sync);
