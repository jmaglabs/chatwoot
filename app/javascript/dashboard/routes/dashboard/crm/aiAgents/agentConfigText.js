import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { providerName } from '../../settings/crmAi/helpers';

// The configuration of an agent in words: the names of its fields and what each
// one holds, for the history and for the comparison of a draft.
// agents: ref with the AI agents of the account, to name the ones it passes to.
export const useAgentConfigText = agents => {
  const { t } = useI18n();
  const teams = useMapGetter('teams/getTeams');
  const people = useMapGetter('agents/getAgents');

  // Same order and same names as the form.
  const FIELDS = {
    name: () => t('CRM_AI_AGENTS.FORM.NAME'),
    role: () => t('CRM_AI_AGENTS.FORM.ROLE'),
    routing_description: () => t('CRM_AI_AGENTS.FORM.ROUTING_DESCRIPTION'),
    provider: () => t('CRM_AI.CHOICE.PROVIDER'),
    model: () => t('CRM_AI.CHOICE.MODEL'),
    instructions: () => t('CRM_AI_AGENTS.FORM.INSTRUCTIONS'),
    knowledge: () => t('CRM_AI_AGENTS.FORM.KNOWLEDGE'),
    route_agent_ids: () => t('CRM_AI_AGENTS.FORM.ROUTES'),
    capabilities: () => t('CRM_AI_AGENTS.FORM.CAPABILITIES'),
    handoff_team_id: () => t('CRM_AI_AGENTS.FORM.HANDOFF_TEAM'),
    handoff_assignee_id: () => t('CRM_AI_AGENTS.FORM.HANDOFF_ASSIGNEE'),
    handoff_message: () => t('CRM_AI_AGENTS.FORM.HANDOFF_MESSAGE'),
    max_replies_per_conversation: () => t('CRM_AI_AGENTS.FORM.REPLY_LIMIT'),
  };
  const fieldNames = fields =>
    (fields || []).map(field => FIELDS[field]?.() || field).join(', ');

  const CAPABILITY_LABELS = {
    handoff: () => t('CRM_AI_AGENTS.CAPABILITIES.HANDOFF'),
    move_card: () => t('CRM_AI_AGENTS.CAPABILITIES.MOVE_CARD'),
    open_case: () => t('CRM_AI_AGENTS.CAPABILITIES.OPEN_CASE'),
    schedule_followup: () => t('CRM_AI_AGENTS.CAPABILITIES.SCHEDULE_FOLLOWUP'),
  };

  // What a configuration names may be gone since then.
  const nameIn = (list, id) =>
    (list || []).find(item => item.id === id)?.name ||
    t('CRM_AI_AGENTS.VERSIONS.GONE');

  const VALUES = {
    role: value =>
      value === 'triage'
        ? t('CRM_AI_AGENTS.ROLES.TRIAGE')
        : t('CRM_AI_AGENTS.ROLES.SPECIALIST'),
    provider: value => providerName(value),
    route_agent_ids: ids => ids?.map(id => nameIn(agents.value, id)).join(', '),
    capabilities: items =>
      items?.map(item => CAPABILITY_LABELS[item]?.() || item).join(', '),
    handoff_team_id: id => id && nameIn(teams.value, id),
    handoff_assignee_id: id => id && nameIn(people.value, id),
  };
  const valueText = (field, config) => {
    const value = config[field];
    return (
      (VALUES[field] ? VALUES[field](value) : value) ||
      t('CRM_AI_AGENTS.VERSIONS.BLANK')
    );
  };

  return { FIELDS, fieldNames, valueText };
};
