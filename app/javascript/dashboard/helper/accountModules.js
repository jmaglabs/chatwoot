// Fork modules turned on or off per account in Super Admin (featureFlags.js
// ACCOUNT_MODULE_FLAGS). An off module is hidden from the sidebar and the nav
// hubs (usePolicy.shouldShow) and its routes show "module not available"
// (Dashboard.vue). Turning it off deletes nothing.
import { ACCOUNT_MODULE_FLAGS } from 'dashboard/featureFlags';
import { isWhatsappWebProvider } from 'shared/constants/whatsappWeb';

export const isAccountModuleFlag = flag => ACCOUNT_MODULE_FLAGS.includes(flag);

// Off only once the account is loaded, so nothing disappears while it loads.
// A list is a page of several modules: off only when all of them are.
export const isAccountModuleOff = (account, flag) =>
  Boolean(account?.id) &&
  [flag]
    .flat()
    .every(item => isAccountModuleFlag(item) && !account.features?.[item]);

// The module flag of the deepest matched route that is off, or null.
export const unavailableRouteModule = (account, matchedRoutes = []) => {
  const flags = matchedRoutes.map(route => route.meta?.featureFlag);
  const off = flags.reverse().find(flag => isAccountModuleOff(account, flag));
  return [off].flat()[0] || null;
};

// Resources behind each card of the "new inbox" channel picker
// (settings/inbox/ChannelList.vue): a card shows while any of them is on.
export const CHANNEL_CARD_MODULES = {
  website: ['channel_website'],
  facebook: ['channel_facebook'],
  whatsapp: [
    'channel_whatsapp_cloud',
    'channel_whatsapp_embedded',
    'channel_whatsapp_waha',
    'channel_twilio',
  ],
  sms: ['channel_sms', 'channel_twilio'],
  email: ['channel_email'],
  api: ['channel_api'],
  telegram: ['channel_telegram'],
  line: ['channel_line'],
  instagram: ['channel_instagram'],
  twilio_voice: ['channel_twilio'],
  tiktok: ['channel_tiktok'],
};

export const isChannelCardOn = (account, key) => {
  const flags = CHANNEL_CARD_MODULES[key];
  if (!flags) return true;
  return flags.some(flag => !isAccountModuleOff(account, flag));
};

// Resource of each WhatsApp provider step (settings/inbox/channels/Whatsapp.vue).
// The manual setup, 360dialog and unknown providers create Cloud API inboxes.
export const WHATSAPP_PROVIDER_MODULES = {
  whatsapp: 'channel_whatsapp_embedded',
  whatsapp_embedded: 'channel_whatsapp_embedded',
  whatsapp_cloud: 'channel_whatsapp_cloud',
  whatsapp_manual: 'channel_whatsapp_cloud',
  '360dialog': 'channel_whatsapp_cloud',
  twilio: 'channel_twilio',
  waha: 'channel_whatsapp_waha',
  // Evolution API, Uazapi and Z-API share the WAHA resource (WhatsApp by QR code).
  evolution: 'channel_whatsapp_waha',
  uazapi: 'channel_whatsapp_waha',
  zapi: 'channel_whatsapp_waha',
  unofficial: 'channel_whatsapp_waha',
};

export const whatsappProviderModule = provider =>
  WHATSAPP_PROVIDER_MODULES[provider] || 'channel_whatsapp_cloud';

const INBOX_CHANNEL_MODULES = {
  'Channel::WebWidget': 'channel_website',
  'Channel::FacebookPage': 'channel_facebook',
  'Channel::Email': 'channel_email',
  'Channel::Api': 'channel_api',
  'Channel::Telegram': 'channel_telegram',
  'Channel::Line': 'channel_line',
  'Channel::Instagram': 'channel_instagram',
  'Channel::Tiktok': 'channel_tiktok',
  'Channel::TwilioSms': 'channel_twilio',
  'Channel::TwilioVoice': 'channel_twilio',
  'Channel::Sms': 'channel_sms',
};

// Resource that creates inboxes like this one, or null. An embedded signup
// WhatsApp inbox belongs to the embedded resource, the rest by provider.
export const inboxChannelModule = inbox => {
  if (!inbox?.channel_type) return null;
  if (inbox.channel_type === 'Channel::Whatsapp') {
    if (isWhatsappWebProvider(inbox.provider)) return 'channel_whatsapp_waha';
    if (inbox.provider_config?.source === 'embedded_signup')
      return 'channel_whatsapp_embedded';
    return 'channel_whatsapp_cloud';
  }
  return INBOX_CHANNEL_MODULES[inbox.channel_type] || null;
};

// The resource of an existing inbox that is off now (the inbox keeps
// working; the settings page only warns), or null.
export const offInboxChannelModule = (account, inbox) => {
  const flag = inboxChannelModule(inbox);
  return flag && isAccountModuleOff(account, flag) ? flag : null;
};
