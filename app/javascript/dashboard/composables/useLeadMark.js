import { useI18n } from 'vue-i18n';

// Readable origin of the "lead" mark of a contact: a rule, a lead source or
// someone of the team.
export const useLeadMark = () => {
  const { t } = useI18n();

  const originText = (origin, name) => {
    if (origin === 'manual') {
      return name
        ? t('CRM_LEADS.ORIGIN.MANUAL_BY', { name })
        : t('CRM_LEADS.ORIGIN.MANUAL');
    }
    if (origin === 'lead_source') {
      return name
        ? t('CRM_LEADS.ORIGIN.LEAD_SOURCE', { name })
        : t('CRM_LEADS.ORIGIN.LEAD_SOURCE_DELETED');
    }
    return name
      ? t('CRM_LEADS.ORIGIN.RULE', { name })
      : t('CRM_LEADS.ORIGIN.RULE_DELETED');
  };

  return { originText };
};
