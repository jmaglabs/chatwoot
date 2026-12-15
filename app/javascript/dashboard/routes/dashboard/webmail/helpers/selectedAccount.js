import { LocalStorage } from 'shared/helpers/localStorage';

// Remembers the email account picked in the mailbox top bar, per user and
// Chatwoot account. "Todas as contas" is stored as no value.
export const SELECTED_INBOX_STORE = 'chatwoot_webmail_selected_inbox';

const storeKey = (userId, accountId) => `${userId}:${accountId}`;

const toInboxId = value => {
  const number = Number(value);
  return Number.isInteger(number) && number > 0 ? number : null;
};

export const getStoredInboxId = ({ userId, accountId } = {}) => {
  if (!userId || !accountId) return null;
  return toInboxId(
    LocalStorage.getFromJsonStore(
      SELECTED_INBOX_STORE,
      storeKey(userId, accountId)
    )
  );
};

export const storeInboxId = ({ userId, accountId, inboxId } = {}) => {
  if (!userId || !accountId) return;
  const key = storeKey(userId, accountId);
  const value = toInboxId(inboxId);
  if (value) {
    LocalStorage.updateJsonStore(SELECTED_INBOX_STORE, key, value);
  } else {
    LocalStorage.deleteFromJsonStore(SELECTED_INBOX_STORE, key);
  }
};

// Decides which inbox the page shows. The URL wins when it points to an
// inbox the user can access; otherwise the remembered inbox is restored.
// `redirect` tells the page to rewrite the URL to match.
export const resolveInboxSelection = ({
  queryInboxId,
  storedInboxId,
  accessibleInboxIds = [],
} = {}) => {
  const accessible = new Set(accessibleInboxIds.map(Number));
  const fromQuery = toInboxId(queryInboxId);
  if (fromQuery) {
    return accessible.has(fromQuery)
      ? { inboxId: fromQuery, redirect: false }
      : { inboxId: null, redirect: true };
  }
  const stored = toInboxId(storedInboxId);
  if (stored && accessible.has(stored)) {
    return { inboxId: stored, redirect: true };
  }
  return { inboxId: null, redirect: false };
};
