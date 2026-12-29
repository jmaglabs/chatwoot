import { useI18n } from 'vue-i18n';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import {
  ITEM_UNKNOWN_KEY,
  changedFields,
  generateLogActionKey,
  generateTranslationPayload,
  itemKey,
  localizeAccountUserPayload,
} from 'dashboard/helper/auditlogHelper';

/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const joined = value => (Array.isArray(value) ? value.join(', ') : value);

// The line of a change in the settings (a row of the audit log), as it is
// written for each kind of change in helper/auditlogHelper.js.
export const useAuditText = () => {
  const { t, te } = useI18n();
  const store = useStore();
  const agents = useMapGetter('agents/getAgents');
  const customRoles = useMapGetter('customRole/getCustomRoles');

  // The people and the roles named in the changes.
  const loadNames = () => {
    store.dispatch('agents/get');
    store.dispatch('customRole/getCustomRole');
  };

  const actorLabel = (kind, id) =>
    t(`AUDIT_LOGS.ACTOR.${kind.toUpperCase()}`, { id });

  // A role deleted later keeps only its number.
  const roleName = id =>
    customRoles.value.find(role => role.id === id)?.name ||
    t('AUDIT_LOGS.CUSTOM_ROLE.DELETED_ROLE', { id });

  const auditText = audit => {
    const raw = generateTranslationPayload(audit, agents.value, actorLabel);
    const payload =
      audit.auditable_type === 'AccountUser'
        ? localizeAccountUserPayload(
            raw,
            word => t(`AUDIT_LOGS.ACCOUNT_USER_VALUES.${word}`),
            roleName
          )
        : raw;
    const item = itemKey(audit.auditable_type);
    // item and action: for what is told in the same way for every record.
    return t(generateLogActionKey(audit), {
      item: t(te(item) ? item : ITEM_UNKNOWN_KEY),
      action: audit.action,
      ...payload,
      attributes: joined(payload.attributes),
      values: joined(payload.values),
    }).trim();
  };

  // "Mudou: nome, cor". A column without a text of its own is left out.
  const changedText = audit => {
    const fields = changedFields(audit)
      .map(field => `AUDIT_LOGS.FIELDS.${field.toUpperCase()}`)
      .filter(key => te(key))
      .map(key => t(key));
    return (
      fields.length > 0 &&
      t('AUDIT_LOGS.ITEM.CHANGED', { fields: [...new Set(fields)].join(', ') })
    );
  };

  // A person who no longer exists has only a number.
  const auditActor = audit => actorLabel('removed', audit.user_id);

  return { loadNames, auditText, auditActor, changedText };
};
