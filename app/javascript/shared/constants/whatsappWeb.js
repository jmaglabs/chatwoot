// WhatsApp providers that link a regular WhatsApp account by QR code (WhatsApp Web): no Meta
// templates and no 24-hour window. WAHA has its own code on the server; the others share
// Whatsapp::Qr. They all use the same connection screens (settings/inbox/channels/waha).
export const WHATSAPP_QR_PROVIDERS = ['evolution', 'uazapi', 'zapi'];
export const WHATSAPP_WEB_PROVIDERS = ['waha', ...WHATSAPP_QR_PROVIDERS];

export const WHATSAPP_WEB_PROVIDER_NAMES = {
  waha: 'WAHA',
  evolution: 'Evolution API',
  uazapi: 'Uazapi',
  zapi: 'Z-API',
};

export const isWhatsappWebProvider = provider =>
  WHATSAPP_WEB_PROVIDERS.includes(provider);
