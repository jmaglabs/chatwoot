import { useI18n } from 'vue-i18n';

// Why the AI gave no score to a conversation or a call; '' for one with a score.
// Literal keys, so the i18n checks see every text.
export const useRatingWhy = () => {
  const { t } = useI18n();

  const WHY_STATUS = {
    no_transcript: () => t('ACTIVITY_LOG.RATING.WHY.NO_TRANSCRIPT'),
    error: () => t('ACTIVITY_LOG.RATING.WHY.ERROR'),
    no_customer: () => t('ACTIVITY_LOG.RATING.WHY.NO_CUSTOMER'),
    not_applicable: () => t('ACTIVITY_LOG.RATING.WHY.NOT_APPLICABLE'),
  };
  const WHY_AUDIO = {
    no_speech: () => t('ACTIVITY_LOG.RATING.WHY.NO_SPEECH'),
    audio_too_long: () => t('ACTIVITY_LOG.RATING.WHY.AUDIO_TOO_LONG'),
    audio_too_big: () => t('ACTIVITY_LOG.RATING.WHY.AUDIO_TOO_BIG'),
    audio_format: () => t('ACTIVITY_LOG.RATING.WHY.AUDIO_FORMAT'),
    audio_unreadable: () => t('ACTIVITY_LOG.RATING.WHY.AUDIO_UNREADABLE'),
    audio_unsupported: () => t('ACTIVITY_LOG.RATING.WHY.AUDIO_UNSUPPORTED'),
  };

  return ({ status, call_data: call }) =>
    (WHY_AUDIO[call?.reason] || WHY_STATUS[status])?.() || '';
};
