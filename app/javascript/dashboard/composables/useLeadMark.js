import { useI18n } from 'vue-i18n';
import {
  LEAD_STATUSES,
  LEAD_STYLES,
  LEAD_TEMPERATURES,
} from 'dashboard/components-next/Contacts/Leads/lead';

// Readable texts of the "lead" mark of a contact: where it came from (a rule, a
// lead source, the AI prospecting or someone of the team), its situation and its
// temperature.
export const useLeadMark = () => {
  const { t } = useI18n();

  const originText = (origin, name) => {
    if (origin === 'manual') {
      return name
        ? t('CRM_LEADS.ORIGIN.MANUAL_BY', { name })
        : t('CRM_LEADS.ORIGIN.MANUAL');
    }
    if (origin === 'prospector') {
      return name
        ? t('CRM_LEADS.ORIGIN.PROSPECTOR', { name })
        : t('CRM_LEADS.ORIGIN.PROSPECTOR_NO_NAME');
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

  // `field` is "status" or "temperature".
  const fieldText = field => t(`CRM_LEADS.${field.toUpperCase()}.LABEL`);
  const valueText = (field, value) =>
    t(`CRM_LEADS.${field.toUpperCase()}.${(value || 'none').toUpperCase()}`);

  // Why the system changed a temperature by itself (Temperatura automática).
  const autoReasonText = reason =>
    t(`CRM_LEADS.TEMPERATURE.REASONS.${reason.toUpperCase()}`);

  const lostReasonText = (reason, text) =>
    reason === 'other' && text
      ? text
      : t(`CRM_LEADS.LOST_REASON.${reason.toUpperCase()}`);

  // Items for RowMenu. Without `current` nothing is marked as the present value.
  const leadOptions = (field, current) => {
    const values =
      field === 'status' ? LEAD_STATUSES : [...LEAD_TEMPERATURES, 'none'];
    return values.map(value => ({
      key: value,
      label: valueText(field, value),
      icon: LEAD_STYLES[field][value].icon,
      ...(current !== undefined && { isActive: value === (current || 'none') }),
    }));
  };

  return {
    originText,
    fieldText,
    valueText,
    lostReasonText,
    autoReasonText,
    leadOptions,
  };
};
