import { useI18n } from 'vue-i18n';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import {
  generateLogActionKey,
  generateTranslationPayload,
  localizeAccountUserPayload,
} from 'dashboard/helper/auditlogHelper';

/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const joined = value => (Array.isArray(value) ? value.join(', ') : value);

// The line of a change in the settings (a row of the audit log), as it is
// written for each kind of change in helper/auditlogHelper.js.
export const useAuditText = () => {
  const { t } = useI18n();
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
    const raw = generateTranslationPayload(
      audit,
      agents.value,
      name => t(`ACCOUNT_MODULES.NAMES.${name}`),
      actorLabel
    );
    const payload =
      audit.auditable_type === 'AccountUser'
        ? localizeAccountUserPayload(
            raw,
            word => t(`AUDIT_LOGS.ACCOUNT_USER_VALUES.${word}`),
            roleName
          )
        : raw;
    // type and action: for a change with no text of its own.
    return t(generateLogActionKey(audit, agents.value), {
      type: audit.auditable_type,
      action: audit.action,
      ...payload,
      attributes: joined(payload.attributes),
      values: joined(payload.values),
    });
  };

  // Someone of the platform, or a person who left and has only a number.
  const auditActor = audit =>
    audit.user_kind === 'super_admin'
      ? actorLabel('super_admin')
      : actorLabel('removed', audit.user_id);

  return { loadNames, auditText, auditActor };
};
