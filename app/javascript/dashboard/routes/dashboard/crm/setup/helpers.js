// Configuração inicial (crm/setup): steps, the channels offered first and when
// it opens by itself.
export const SETUP_STEPS = ['channels', 'ai', 'agent', 'done'];

// The channels most accounts start with, in this order. Each one opens the
// usual "new inbox" screen of that channel (settings_inboxes_page_channel).
export const SETUP_CHANNELS = [
  'whatsapp',
  'instagram',
  'facebook',
  'website',
  'email',
  'telegram',
];

const openedKey = accountId => `crm_setup_opened_${accountId}`;

// It opens by itself at most once a day per browser, for an administrator of
// an active account whose setup is still pending, and only when they land on
// the account (the conversations home). Leaving it never traps anyone: the
// next navigation goes where they asked, and "Sair da configuração" ends it.
export const shouldOpenSetup = ({
  account,
  isAdmin,
  toName,
  storage,
  today = new Date().toISOString().slice(0, 10),
}) => {
  if (!isAdmin || account?.status !== 'active') return false;
  if (account?.crm_setup !== 'pending') return false;
  if (toName !== 'home') return false;
  try {
    // Reading window.localStorage itself can throw (blocked storage).
    const store = storage || window.localStorage;
    if (store.getItem(openedKey(account.id)) === today) return false;
    store.setItem(openedKey(account.id), today);
  } catch (_) {
    return false;
  }
  return true;
};
