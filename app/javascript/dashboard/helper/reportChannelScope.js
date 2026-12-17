import { ref } from 'vue';

// Reports count conversation channels (WhatsApp, website, social...) by default and leave email inboxes out.
// The choice is kept in this browser and sent to the API as channel_scope.
export const REPORT_CHANNEL_SCOPES = ['channels', 'email', 'all'];
export const DEFAULT_REPORT_CHANNEL_SCOPE = 'channels';
const STORAGE_KEY = 'chatwoot_report_channel_scope';

const readStoredScope = () => {
  try {
    const stored = window.localStorage.getItem(STORAGE_KEY);
    return REPORT_CHANNEL_SCOPES.includes(stored)
      ? stored
      : DEFAULT_REPORT_CHANNEL_SCOPE;
  } catch {
    return DEFAULT_REPORT_CHANNEL_SCOPE;
  }
};

export const reportChannelScope = ref(readStoredScope());

export const getReportChannelScope = () => reportChannelScope.value;

export const setReportChannelScope = scope => {
  if (!REPORT_CHANNEL_SCOPES.includes(scope)) return;

  reportChannelScope.value = scope;
  try {
    window.localStorage.setItem(STORAGE_KEY, scope);
  } catch {
    // Private mode or full storage: the choice lasts until the page reloads
  }
};

const EMAIL_CHANNEL = 'Channel::Email';

// Inboxes a scope counts: "channels" leaves email out, "email" keeps only
// email and "all" keeps every inbox. Used by the inbox filters of reports.
export const inboxesForScope = (
  inboxes = [],
  scope = reportChannelScope.value
) => {
  const isEmail = inbox => inbox.channel_type === EMAIL_CHANNEL;
  if (scope === 'email') return inboxes.filter(isEmail);
  if (scope === 'channels') return inboxes.filter(inbox => !isEmail(inbox));
  return inboxes;
};
