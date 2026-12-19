import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import { useMapGetter } from 'dashboard/composables/store';
import { providerName } from '../../settings/crmAi/helpers';

// The configuration of an agent in words: the names of its fields and what each
// one holds, for the history and for the comparison of a draft.
// agents: ref with the AI agents of the account, to name the ones it passes to.
export const useAgentConfigText = agents => {
  const { t } = useI18n();
  const teams = useMapGetter('teams/getTeams');
  const people = useMapGetter('agents/getAgents');
  // null: the list could not be loaded.
  const articles = ref(null);
  const files = ref(null);

  // Only for the names: without them the rest still shows.
  const loadKnowledge = async () => {
    const [items, uploads] = await Promise.allSettled([
      CrmKnowledgeItemsAPI.get(),
      CrmKnowledgeFilesAPI.get(),
    ]);
    articles.value =
      items.value?.data.payload?.map(({ id, title }) => ({
        id,
        name: title,
      })) || null;
    files.value = uploads.value?.data.payload || null;
  };

  // Same order and same names as the form.
  const FIELDS = {
    name: () => t('CRM_AI_AGENTS.FORM.NAME'),
    role: () => t('CRM_AI_AGENTS.FORM.ROLE'),
    routing_description: () => t('CRM_AI_AGENTS.FORM.ROUTING_DESCRIPTION'),
    provider: () => t('CRM_AI.CHOICE.PROVIDER'),
    model: () => t('CRM_AI.CHOICE.MODEL'),
    instructions: () => t('CRM_AI_AGENTS.FORM.INSTRUCTIONS'),
    knowledge_scope: () => t('CRM_AI_AGENTS.FORM.KNOWLEDGE'),
    knowledge_item_ids: () => t('CRM_AI_AGENTS.VERSIONS.ARTICLES'),
    knowledge_file_ids: () => t('CRM_AI_AGENTS.VERSIONS.FILES'),
    knowledge: () => t('CRM_AI_AGENTS.VERSIONS.OLD_KNOWLEDGE'),
    hear_audio: () => t('CRM_AI_AGENTS.MEDIA.HEAR_AUDIO'),
    see_images: () => t('CRM_AI_AGENTS.MEDIA.SEE_IMAGES'),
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

  const namesIn = (list, ids) =>
    ids?.map(id => (list ? nameIn(list, id) : `#${id}`)).join(', ');

  const yesOrNo = value =>
    value ? t('CRM_AI_AGENTS.MEDIA.YES') : t('CRM_AI_AGENTS.MEDIA.NO');

  const VALUES = {
    hear_audio: yesOrNo,
    see_images: yesOrNo,
    role: value =>
      value === 'triage'
        ? t('CRM_AI_AGENTS.ROLES.TRIAGE')
        : t('CRM_AI_AGENTS.ROLES.SPECIALIST'),
    provider: value => providerName(value),
    knowledge_scope: value =>
      value === 'selected'
        ? t('CRM_AI_AGENTS.KNOWLEDGE.SELECTED')
        : t('CRM_AI_AGENTS.KNOWLEDGE.ALL'),
    knowledge_item_ids: ids => namesIn(articles.value, ids),
    knowledge_file_ids: ids => namesIn(files.value, ids),
    route_agent_ids: ids => ids?.map(id => nameIn(agents.value, id)).join(', '),
    capabilities: items =>
      items?.map(item => CAPABILITY_LABELS[item]?.() || item).join(', '),
    handoff_team_id: id => id && nameIn(teams.value, id),
    handoff_assignee_id: id => id && nameIn(people.value, id),
  };
  // The lists only matter when the agent does not read the whole base, and the
  // old text only when the version still has one.
  const isShown = (field, config) => {
    if (field === 'knowledge') return Boolean(config.knowledge);
    if (field === 'knowledge_item_ids' || field === 'knowledge_file_ids') {
      return config.knowledge_scope === 'selected';
    }
    return true;
  };
  const shownFields = config =>
    Object.keys(FIELDS).filter(field => isShown(field, config));
  const valueText = (field, config) => {
    const value = config[field];
    return (
      (VALUES[field] ? VALUES[field](value) : value) ||
      t('CRM_AI_AGENTS.VERSIONS.BLANK')
    );
  };

  return { FIELDS, fieldNames, shownFields, valueText, loadKnowledge };
};
