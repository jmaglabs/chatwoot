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

// The assistant of the first agent (Crm::Ai::SetupAssistant): answers per
// interview and what it may propose, as checked by the server.
export const ASSISTANT_LIMITS = {
  TURNS: 12,
  MESSAGE: 2000,
  FACTS: 10,
  FACT: 300,
  ARTICLES: 5,
  ARTICLE_TITLE: 150,
  ARTICLE: 4000,
  NAME: 80,
  INSTRUCTIONS: 8000,
  HANDOFF_MESSAGE: 1000,
};

const ASSISTANT_ERRORS = {
  disabled: 'CRM_SETUP.ASSISTANT.ERRORS.DISABLED',
  provider_missing: 'CRM_SETUP.ASSISTANT.ERRORS.PROVIDER_MISSING',
  over_budget: 'CRM_SETUP.ASSISTANT.ERRORS.OVER_BUDGET',
  unauthorized: 'CRM_SETUP.ASSISTANT.ERRORS.UNAUTHORIZED',
  payment_required: 'CRM_SETUP.ASSISTANT.ERRORS.PAYMENT_REQUIRED',
  invalid_answer: 'CRM_SETUP.ASSISTANT.ERRORS.INVALID_ANSWER',
};

// The i18n key of a failed assistant call (422 body { error, reason }).
export const assistantErrorKey = body =>
  ASSISTANT_ERRORS[body?.reason] || 'CRM_SETUP.ASSISTANT.ERRORS.FAILED';

// Steps of the full guide (SetupGuidePage), in order. Each one has TITLE, WHERE
// and TEXT in CRM_SETUP.GUIDE.STEPS.<id>, and EXAMPLE when example is true.
export const GUIDE_STEPS = [
  { id: 'OPEN' },
  { id: 'CHANNELS' },
  { id: 'KEY' },
  { id: 'BUDGET' },
  { id: 'ASSISTANT', example: true },
  { id: 'MANUAL', example: true },
  { id: 'DONE' },
  { id: 'TEST', example: true },
  { id: 'INBOX' },
  { id: 'WATCH' },
];
