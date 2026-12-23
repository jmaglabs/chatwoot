import { providerName } from '../crmAi/helpers';

// Integrações is the one place where the account keeps the keys of outside
// services: the AI providers, the voices and the web search. Each service has
// a card with its status and its own page (Credential.vue) with the key form,
// the connection test, replace, remove and who uses it. The other pages only
// show whether a key is saved and take the admin here.
//
// The keys stay where they always were (crm_ai_provider_keys,
// crm_ai_voice_keys and crm_ai_web_search_keys, encrypted); only the screen
// moved. The credentials of an inbox (WhatsApp token, Twilio, Meta app secret
// and App ID) stay in the inbox: they belong to a channel, not to the account.

export const CREDENTIAL_ROUTE = 'settings_integrations_credential';

// In the order of the Integrações page. Each group reads its list of the CRM
// AI settings endpoint.
export const CREDENTIAL_GROUPS = [
  { id: 'ai', icon: 'i-lucide-sparkles', list: data => data?.provider_status },
  { id: 'voice', icon: 'i-lucide-audio-lines', list: data => data?.voice },
  { id: 'web_search', icon: 'i-lucide-globe', list: data => data?.web_search },
];

// Groups of the Integrações page: the keys above, then the rest.
export const INTEGRATION_GROUPS = ['ai', 'voice', 'web_search', 'other'];

// A key whose page already existed in Integrações before this place.
const OWN_PAGES = { serper: 'settings_integrations_serper' };
const ICONS = { serper: 'i-lucide-search' };

export const credentialGroup = id =>
  CREDENTIAL_GROUPS.find(group => group.id === id) || null;

// Where the card of one service opens: { name, params } without the account,
// for accountScopedRoute(name, params).
export const credentialRoute = (group, service) =>
  OWN_PAGES[service]
    ? { name: OWN_PAGES[service], params: {} }
    : { name: CREDENTIAL_ROUTE, params: { group, service } };

// configured: a key is saved; off: saved but turned off (voice and web search
// keys can be turned off and stay saved).
export const credentialState = provider => {
  if (!provider?.key_present) return 'missing';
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
    name: providerName(provider.id),
    icon: ICONS[provider.id] || group.icon,
    state: credentialState(provider),
    hint: provider.key_present ? provider.key_hint : null,
  }));
};

// The service of one group, as the API sends it (for its page).
export const findCredential = (data, groupId, service) =>
  (credentialGroup(groupId)?.list(data)?.providers || []).find(
    provider => provider.id === service
  ) || null;
