import { useI18n } from 'vue-i18n';
import {
  durationParts,
  formatDate,
  formatDateTime,
  secondsSince,
} from '../helpers/time';

// Short, translated texts for durations, dates, priorities and stage kinds.
export const useFunnelFormat = () => {
  const { t, locale } = useI18n();

  const duration = seconds => {
    const { unit, count } = durationParts(seconds);
    if (unit === 'days') return t('CRM_FUNNELS.TIME.DURATION.DAYS', { count });
    if (unit === 'hours')
      return t('CRM_FUNNELS.TIME.DURATION.HOURS', { count });
    if (unit === 'minutes') {
      return t('CRM_FUNNELS.TIME.DURATION.MINUTES', { count });
    }
    return t('CRM_FUNNELS.TIME.DURATION.LESS_THAN_A_MINUTE');
  };

  const timeAgo = isoDate => {
    const { unit, count } = durationParts(secondsSince(isoDate));
    if (unit === 'days') return t('CRM_FUNNELS.TIME.AGO.DAYS', { count });
    if (unit === 'hours') return t('CRM_FUNNELS.TIME.AGO.HOURS', { count });
    if (unit === 'minutes') return t('CRM_FUNNELS.TIME.AGO.MINUTES', { count });
    return t('CRM_FUNNELS.TIME.AGO.NOW');
  };

  const priorityLabel = priority =>
    ({
      low: t('CRM_FUNNELS.PRIORITIES.LOW'),
      medium: t('CRM_FUNNELS.PRIORITIES.MEDIUM'),
      high: t('CRM_FUNNELS.PRIORITIES.HIGH'),
      urgent: t('CRM_FUNNELS.PRIORITIES.URGENT'),
    })[priority] || '';

  const kindLabel = kind =>
    ({
      open: t('CRM_FUNNELS.KINDS.OPEN'),
      won: t('CRM_FUNNELS.KINDS.WON'),
      lost: t('CRM_FUNNELS.KINDS.LOST'),
    })[kind] || '';

  return {
    duration,
    timeAgo,
    date: isoDate => formatDate(locale.value, isoDate),
    dateTime: isoDate => formatDateTime(locale.value, isoDate),
    priorityLabel,
    kindLabel,
  };
};
