import { providerName } from '../crmAi/helpers';

// Integrações is the one place where the account keeps the keys of outside
// services: the AI providers, the voices and the web search. Each service has
// a card with its status and its own page (Credential.vue) with the key form,
// the connection test, replace, remove and who uses it. The other pages only
// show whether a key is saved and take the admin here.
//
// The keys stay where they always were (crm_ai_provider_keys,
// crm_ai_voice_keys and crm_ai_web_search_keys, encrypted); only the screen
// moved. The ads connections (the Meta token and the Google Ads login) live
// here too; their ad accounts, inboxes and terms stay on their own pages. The
// credentials of an inbox (WhatsApp token, Twilio, Meta app secret and App ID)
// stay in the inbox: they belong to a channel, not to the account.

export const CREDENTIAL_ROUTE = 'settings_integrations_credential';

// In the order of the Integrações page. The first three read their list of the
// CRM AI settings endpoint; ads reads the list adsCredentials builds.
export const CREDENTIAL_GROUPS = [
  { id: 'ai', icon: 'i-lucide-sparkles', list: data => data?.provider_status },
  { id: 'voice', icon: 'i-lucide-audio-lines', list: data => data?.voice },
  { id: 'web_search', icon: 'i-lucide-globe', list: data => data?.web_search },
  { id: 'ads', icon: 'i-lucide-megaphone', list: data => data?.ads },
];

// Groups of the Integrações page: the keys above, then the rest.
export const INTEGRATION_GROUPS = ['ai', 'voice', 'web_search', 'ads', 'other'];

// A key whose page already existed in Integrações before this place.
const OWN_PAGES = { serper: 'settings_integrations_serper' };

// A key that serves more than one group has one card, in its main group:
// OpenRouter (the AI models, images, audios and voices) lives in IA. Its key
// stays where it was saved (crm_ai_voice_keys); in Voz it shows only on the
// AI settings, linking to the same page.
const SHARED_KEYS = { voice: { openrouter: 'ai' } };
export const sharedGroup = (group, service) =>
  SHARED_KEYS[group]?.[service] || null;
const ICONS = {
  serper: 'i-lucide-search',
  meta: 'i-lucide-target',
  google_ads: 'i-lucide-badge-dollar-sign',
};
const NAMES = { meta: 'Meta', google_ads: 'Google Ads' };
export const serviceName = id => NAMES[id] || providerName(id);

// The pages that keep the rest of each ads connection (ad accounts, inboxes,
// terms), linked from its card.
export const ADS_PAGES = {
  meta: 'meta_capi_settings',
  google_ads: 'google_ads_settings',
};

const REFUSED_TOKEN = ['invalid', 'missing_permission'];

// How Meta sees the saved token. Without the Conversions API module (only the
// ad costs), its permissions do not matter.
export const metaTokenStatus = settings => {
  const status = settings?.token_status || 'missing';
  const adsOnly = !settings?.module_enabled && !!settings?.ads;
  return adsOnly && status === 'missing_permission' ? 'ok' : status;
};

// The ads group in the shape of the other groups, from the Meta connection and
// the Google Ads login settings (either can be missing: not loaded or off).
export const adsCredentials = ({ meta, google } = {}) => {
  const providers = [];
  if (meta) {
    providers.push({
      id: 'meta',
      key_present: !!meta.token_configured,
      key_hint: meta.token_hint || null,
      refused: REFUSED_TOKEN.includes(metaTokenStatus(meta)),
    });
  }
  if (google) {
    providers.push({
      id: 'google_ads',
      // A login with Google, not a key: no end of key to show.
      login: true,
      key_present: !!google.connected,
      refused: google.token_status === 'invalid',
    });
  }
  return { ads: { providers } };
};

export const credentialGroup = id =>
  CREDENTIAL_GROUPS.find(group => group.id === id) || null;

// Where the card of one service opens: { name, params } without the account,
// for accountScopedRoute(name, params).
export const credentialRoute = (group, service) =>
  OWN_PAGES[service]
    ? { name: OWN_PAGES[service], params: {} }
    : {
        name: CREDENTIAL_ROUTE,
        params: { group: sharedGroup(group, service) || group, service },
      };

// configured: a key is saved; off: saved but turned off (voice and web search
// keys can be turned off and stay saved); refused: saved, but the service
// refuses it (ads, or every key of an AI provider).
const everyKeyRefused = provider =>
  Boolean(provider.keys?.length) &&
  provider.keys.every(key => key.last_error_code);
export const credentialState = provider => {
  if (!provider?.key_present) return 'missing';
  if (provider.refused || everyKeyRefused(provider)) return 'refused';
  if (provider.enabled === false) return 'off';
  return 'configured';
};

// The services of one group with their status, never a key: only its last
// characters (hint), as the API sends.
export const credentialItems = (data, groupId) => {
  const group = credentialGroup(groupId);
  const providers = group?.list(data)?.providers || [];
  return providers.map(provider => ({
    id: provider.id,
    group: groupId,
    name: serviceName(provider.id),
    icon: ICONS[provider.id] || group.icon,
    state: credentialState(provider),
    login: !!provider.login,
    count: provider.keys?.length || 1,
    hint: (provider.key_present && provider.key_hint) || null,
  }));
};

// The service of one group, as the API sends it (for its page).
export const findCredential = (data, groupId, service) =>
  (credentialGroup(groupId)?.list(data)?.providers || []).find(
    provider => provider.id === service
  ) || null;
