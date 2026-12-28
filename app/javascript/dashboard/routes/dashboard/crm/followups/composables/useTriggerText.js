import { computed, toValue } from 'vue';
import { useI18n } from 'vue-i18n';

// What starts a follow-up, in plain words. `trigger` (a ref or getter) is
// { type, config, funnels, leadSources }. Empty while something is missing.
export const useTriggerText = trigger => {
  const { t } = useI18n();

  const stageName = ({ config, funnels }) => {
    const funnel = funnels.find(
      item => String(item.id) === String(config.funnel_id)
    );
    const stage = funnel?.stages?.find(
      item => String(item.id) === String(config.stage_id)
    );
    return stage ? `${funnel.name} · ${stage.name}` : '';
  };

  return computed(() => {
    const { type, config, leadSources } = toValue(trigger);
    if (type === 'silence') {
      const hours = Number(config.silence_hours);
      return hours
        ? t('CRM_FOLLOWUPS.TRIGGER.SUMMARY.silence', { count: hours }, hours)
        : '';
    }
    if (type === 'stage_entered') {
      const stage = stageName(toValue(trigger));
      return stage
        ? t('CRM_FOLLOWUPS.TRIGGER.SUMMARY.stage_entered', { stage })
        : '';
    }
    if (type === 'lead_received') {
      const source = leadSources.find(
        item => String(item.id) === String(config.lead_source_id)
      );
      return source
        ? t('CRM_FOLLOWUPS.TRIGGER.SUMMARY.lead_source', { name: source.name })
        : t('CRM_FOLLOWUPS.TRIGGER.SUMMARY.lead_received');
    }
    return type ? t(`CRM_FOLLOWUPS.TRIGGER.SUMMARY.${type}`) : '';
  });
};
