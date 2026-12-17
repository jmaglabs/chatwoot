// Helpers for the Click to WhatsApp ad card (WhatsappReferral.vue).

const PLATFORM_HOSTS = {
  INSTAGRAM: ['instagram.com', 'instagr.am'],
  FACEBOOK: ['facebook.com', 'fb.com', 'fb.me', 'fb.watch'],
};

// Only web links: anything else (javascript:, data:...) is dropped.
export const safeAdUrl = value => {
  if (!value || typeof value !== 'string') return '';

  try {
    const url = new URL(value);
    return ['http:', 'https:'].includes(url.protocol) ? url.toString() : '';
  } catch {
    return '';
  }
};

// Where the ad ran, read from the link of the ad: 'INSTAGRAM', 'FACEBOOK' or
// null when the link is missing or points somewhere else.
export const adPlatform = value => {
  const url = safeAdUrl(value);
  if (!url) return null;

  const host = new URL(url).hostname.toLowerCase();
  const matches = domain => host === domain || host.endsWith(`.${domain}`);

  return (
    Object.keys(PLATFORM_HOSTS).find(platform =>
      PLATFORM_HOSTS[platform].some(matches)
    ) || null
  );
};
