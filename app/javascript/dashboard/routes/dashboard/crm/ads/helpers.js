// Shared by the ads list and the ad page.

// 0 means "all time".
export const PERIOD_DAYS = [7, 30, 90, 0];
export const DEFAULT_PERIOD = 30;

export const periodParams = days => (days ? { days } : {});

export const platformIcon = platform =>
  platform === 'instagram'
    ? 'i-ri-instagram-fill'
    : 'i-ri-facebook-circle-fill';

// Share of the people who clicked that became a sale, rounded.
export const conversionPercent = metrics =>
  metrics?.contacts ? Math.round((metrics.won / metrics.contacts) * 100) : 0;

// Only web links open in a new tab.
export const safeLink = url => {
  try {
    const link = new URL(url);
    return ['http:', 'https:'].includes(link.protocol) ? link.href : null;
  } catch {
    return null;
  }
};

export const browserTimeZone = () =>
  Intl.DateTimeFormat().resolvedOptions().timeZone;
