import { useI18n } from 'vue-i18n';

// Joins short texts with a middle dot, outside the template (no raw text).
export const joinWithDot = (...parts) => parts.join(' · ');

// Name of the network and kind (ad or post) of an ad, with static keys.
export function useAdLabels() {
  const { t } = useI18n();

  const platformLabel = platform => {
    if (platform === 'instagram') return t('CRM_ADS.PLATFORMS.INSTAGRAM');
    if (platform === 'facebook') return t('CRM_ADS.PLATFORMS.FACEBOOK');
    if (platform === 'google') return t('CRM_ADS.PLATFORMS.GOOGLE');
    return t('CRM_ADS.PLATFORMS.UNKNOWN');
  };

  const kindLabel = sourceType =>
    sourceType === 'post' ? t('CRM_ADS.KIND.POST') : t('CRM_ADS.KIND.AD');

  const adTitle = ad => ad?.headline || t('CRM_ADS.NO_TITLE');

  // "Instagram · Ad"
  const adSource = ad =>
    joinWithDot(platformLabel(ad.platform), kindLabel(ad.source_type));

  return { platformLabel, kindLabel, adTitle, adSource };
}
