import { useI18n } from 'vue-i18n';

// Readable condition of a lead rule.
export const useLeadRuleText = () => {
  const { t } = useI18n();

  const conditionLabel = type =>
    ({
      whatsapp_ad: t('CRM_LEADS.CONDITIONS.WHATSAPP_AD'),
      inbox: t('CRM_LEADS.CONDITIONS.INBOX'),
      label: t('CRM_LEADS.CONDITIONS.LABEL'),
      lead_source: t('CRM_LEADS.CONDITIONS.LEAD_SOURCE'),
      first_message: t('CRM_LEADS.CONDITIONS.FIRST_MESSAGE'),
      whatsapp_flow: t('CRM_LEADS.CONDITIONS.WHATSAPP_FLOW'),
    })[type] || '';

  const conditionHint = type =>
    ({
      whatsapp_ad: t('CRM_LEADS.CONDITIONS.HINTS.WHATSAPP_AD'),
      inbox: t('CRM_LEADS.CONDITIONS.HINTS.INBOX'),
      label: t('CRM_LEADS.CONDITIONS.HINTS.LABEL'),
      lead_source: t('CRM_LEADS.CONDITIONS.HINTS.LEAD_SOURCE'),
      first_message: t('CRM_LEADS.CONDITIONS.HINTS.FIRST_MESSAGE'),
      whatsapp_flow: t('CRM_LEADS.CONDITIONS.HINTS.WHATSAPP_FLOW'),
    })[type] || '';

  // With the chosen inbox, label, source or text. A deleted one leaves only
  // the kind of condition.
  const conditionSummary = rule => {
    if (rule.condition_type === 'lead_source' && rule.any_lead_source) {
      return t('CRM_LEADS.CONDITIONS.SUMMARY.ANY_LEAD_SOURCE');
    }
    const summaries = {
      inbox: ['CRM_LEADS.CONDITIONS.SUMMARY.INBOX', rule.inbox_name],
      label: ['CRM_LEADS.CONDITIONS.SUMMARY.LABEL', rule.label_title],
      lead_source: [
        'CRM_LEADS.CONDITIONS.SUMMARY.LEAD_SOURCE',
        rule.lead_source_name,
      ],
      first_message: [
        'CRM_LEADS.CONDITIONS.SUMMARY.FIRST_MESSAGE',
        rule.keyword,
      ],
      whatsapp_flow: [
        'CRM_LEADS.CONDITIONS.SUMMARY.WHATSAPP_FLOW',
        rule.whatsapp_flow_name,
      ],
    };
    const [key, name] = summaries[rule.condition_type] || [];
    return name ? t(key, { name }) : conditionLabel(rule.condition_type);
  };

  return { conditionLabel, conditionHint, conditionSummary };
};
