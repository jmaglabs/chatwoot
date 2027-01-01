import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiToolsAPI from 'dashboard/api/crmAiTools';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import { useMapGetter } from 'dashboard/composables/store';
import { choiceName, providerName } from '../../settings/crmAi/helpers';
import {
  FILTER_LISTS,
  createsImages,
  createsVideos,
  endsNextDay,
  isWholeDay,
} from './helpers';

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
  const funnels = ref(null);
  const tools = ref(null);

  // Only for the names: without them the rest still shows.
  const loadKnowledge = async () => {
    const [items, uploads, funnelList, toolList] = await Promise.allSettled([
      CrmKnowledgeItemsAPI.get(),
      CrmKnowledgeFilesAPI.get(),
      CrmFunnelsAPI.get(),
      CrmAiToolsAPI.get(),
    ]);
    articles.value =
      items.value?.data.payload?.map(({ id, title }) => ({
        id,
        name: title,
      })) || null;
    files.value = uploads.value?.data.payload || null;
    funnels.value = funnelList.value?.data.payload || null;
    tools.value = toolList.value?.data.payload || null;
  };

  // Same order and same names as the form.
  const FIELDS = {
    name: () => t('CRM_AI_AGENTS.FORM.NAME'),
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
    read_pdfs: () => t('CRM_AI_AGENTS.MEDIA.READ_PDFS'),
    see_videos: () => t('CRM_AI_AGENTS.MEDIA.SEE_VIDEOS'),
    voice_reply: () => t('CRM_AI_AGENTS.VOICE.TITLE'),
    voice_provider: () => t('CRM_AI_AGENTS.VOICE.PROVIDER'),
    voice_id: () => t('CRM_AI_AGENTS.VOICE.VOICE'),
    voice_speed: () => t('CRM_AI_AGENTS.VOICE.SPEED'),
    media_creation: () => t('CRM_AI_AGENTS.MEDIA_CREATION.TITLE'),
    image_model: () => t('CRM_AI_AGENTS.MEDIA_CREATION.IMAGE_MODEL'),
    video_model: () => t('CRM_AI_AGENTS.MEDIA_CREATION.VIDEO_MODEL'),
    route_agent_ids: () => t('CRM_AI_AGENTS.FORM.ROUTES'),
    consult_agent_ids: () => t('CRM_AI_AGENTS.FORM.CONSULT'),
    capabilities: () => t('CRM_AI_AGENTS.FORM.CAPABILITIES'),
    tool_choices: () => t('CRM_AI_TOOLS.AGENT.TITLE'),
    action_autonomy: () => t('CRM_AI_AGENTS.AUTONOMY.TITLE'),
    web_search: () => t('CRM_AI_AGENTS.WEB_SEARCH.TITLE'),
    web_search_provider: () => t('CRM_AI_AGENTS.WEB_SEARCH.SERVICE'),
    handoff_team_id: () => t('CRM_AI_AGENTS.FORM.HANDOFF_TEAM'),
    handoff_assignee_id: () => t('CRM_AI_AGENTS.FORM.HANDOFF_ASSIGNEE'),
    handoff_message: () => t('CRM_AI_AGENTS.FORM.HANDOFF_MESSAGE'),
    schedule: () => t('CRM_AI_AGENTS.SCHEDULE.TITLE'),
    closed_on_holidays: () => t('CRM_AI_AGENTS.SCHEDULE.HOLIDAYS'),
    out_of_hours_message: () => t('CRM_AI_AGENTS.SCHEDULE.MESSAGE'),
    filters: () => t('CRM_AI_AGENTS.FILTERS.TITLE'),
  };
  const fieldNames = fields =>
    (fields || []).map(field => FIELDS[field]?.() || field).join(', ');

  const CAPABILITY_LABELS = {
    handoff: () => t('CRM_AI_AGENTS.CAPABILITIES.HANDOFF'),
    move_card: () => t('CRM_AI_AGENTS.CAPABILITIES.MOVE_CARD'),
    open_case: () => t('CRM_AI_AGENTS.CAPABILITIES.OPEN_CASE'),
    schedule_followup: () => t('CRM_AI_AGENTS.CAPABILITIES.SCHEDULE_FOLLOWUP'),
    create_reminder: () => t('CRM_AI_AGENTS.CAPABILITIES.CREATE_REMINDER'),
    add_label: () => t('CRM_AI_AGENTS.CAPABILITIES.ADD_LABEL'),
  };

  // What a configuration names may be gone since then.
  const nameIn = (list, id) =>
    (list || []).find(item => item.id === id)?.name ||
    t('CRM_AI_AGENTS.VERSIONS.GONE');

  const namesIn = (list, ids) =>
    ids?.map(id => (list ? nameIn(list, id) : `#${id}`)).join(', ');

  const yesOrNo = value =>
    value ? t('CRM_AI_AGENTS.MEDIA.YES') : t('CRM_AI_AGENTS.MEDIA.NO');

  // One line per day that it answers; closed days are left out.
  const shiftText = shift => {
    if (isWholeDay(shift)) return t('CRM_AI_AGENTS.SCHEDULE.WHOLE_DAY');
    const hours = `${shift.start} - ${shift.end}`;
    return endsNextDay(shift)
      ? `${hours} (${t('CRM_AI_AGENTS.SCHEDULE.NEXT_DAY')})`
      : hours;
  };
  const scheduleText = days => {
    if (!Array.isArray(days)) return t('CRM_AI_AGENTS.SCHEDULE.ALWAYS');
    return days
      .map((shift, day) =>
        shift?.start
          ? `${t(`CRM_AI_AGENTS.SCHEDULE.DAYS.${day}`)}: ${shiftText(shift)}`
          : null
      )
      .filter(Boolean)
      .join('\n');
  };
  const FILTER_VALUES = {
    keywords: items => items.join(', '),
    include_labels: items => items.join(', '),
    exclude_labels: items => items.join(', '),
    include_funnel_ids: ids => namesIn(funnels.value, ids),
    exclude_funnel_ids: ids => namesIn(funnels.value, ids),
  };
  const filtersText = filters =>
    FILTER_LISTS.filter(list => filters?.[list]?.length)
      .map(
        list =>
          `${t(`CRM_AI_AGENTS.FILTERS.${list.toUpperCase()}`)}: ${FILTER_VALUES[list](filters[list])}`
      )
      .join('\n');

  // One line per tool: its name and how the agent may use it.
  const toolsText = choices =>
    (choices || [])
      .map(choice => {
        const name = tools.value
          ? nameIn(tools.value, choice.tool_id)
          : `#${choice.tool_id}`;
        const mode =
          choice.mode === 'action'
            ? t('CRM_AI_TOOLS.MODES.ACTION')
            : t('CRM_AI_TOOLS.MODES.READ');
        return `${name} (${mode})`;
      })
      .join('\n');

  const WEB_SEARCH_TEXT = {
    account: () => t('CRM_AI_AGENTS.WEB_SEARCH.CHOICES.ACCOUNT'),
    on: () => t('CRM_AI_AGENTS.WEB_SEARCH.CHOICES.ON'),
    off: () => t('CRM_AI_AGENTS.WEB_SEARCH.CHOICES.OFF'),
  };

  const AUTONOMY_TEXT = {
    ask: () => t('CRM_AI_AGENTS.AUTONOMY.ASK'),
    auto: () => t('CRM_AI_AGENTS.AUTONOMY.AUTO'),
  };

  const VOICE_TEXT = {
    off: () => t('CRM_AI_AGENTS.VOICE.MODES.OFF'),
    when_audio: () => t('CRM_AI_AGENTS.VOICE.MODES.WHEN_AUDIO'),
    always: () => t('CRM_AI_AGENTS.VOICE.MODES.ALWAYS'),
  };
  const MEDIA_TEXT = {
    off: () => t('CRM_AI_AGENTS.MEDIA_CREATION.MODES.OFF'),
    images: () => t('CRM_AI_AGENTS.MEDIA_CREATION.MODES.IMAGES'),
    images_and_videos: () =>
      t('CRM_AI_AGENTS.MEDIA_CREATION.MODES.IMAGES_AND_VIDEOS'),
  };
  const speedText = value =>
    !value || Number(value) === 1
      ? t('CRM_AI_AGENTS.VOICE.SPEED_NORMAL')
      : t('CRM_AI_AGENTS.VOICE.SPEED_VALUE', {
          speed: String(value).replace('.', ','),
        });

  const VALUES = {
    schedule: scheduleText,
    closed_on_holidays: yesOrNo,
    filters: filtersText,
    hear_audio: yesOrNo,
    see_images: yesOrNo,
    read_pdfs: yesOrNo,
    see_videos: yesOrNo,
    provider: value => value && choiceName(t, value),
    knowledge_scope: value =>
      value === 'selected'
        ? t('CRM_AI_AGENTS.KNOWLEDGE.SELECTED')
        : t('CRM_AI_AGENTS.KNOWLEDGE.ALL'),
    knowledge_item_ids: ids => namesIn(articles.value, ids),
    knowledge_file_ids: ids => namesIn(files.value, ids),
    route_agent_ids: ids => ids?.map(id => nameIn(agents.value, id)).join(', '),
    consult_agent_ids: ids =>
      ids?.map(id => nameIn(agents.value, id)).join(', '),
    action_autonomy: value => AUTONOMY_TEXT[value]?.() || value,
    capabilities: items =>
      items?.map(item => CAPABILITY_LABELS[item]?.() || item).join(', '),
    tool_choices: toolsText,
    web_search: value => WEB_SEARCH_TEXT[value || 'account']?.() || value,
    web_search_provider: value =>
      value
        ? providerName(value)
        : t('CRM_AI_AGENTS.WEB_SEARCH.SERVICE_ACCOUNT'),
    voice_reply: value => VOICE_TEXT[value || 'off']?.() || value,
    voice_provider: value => value && providerName(value),
    voice_speed: speedText,
    media_creation: value => MEDIA_TEXT[value || 'off']?.() || value,
    handoff_team_id: id => id && nameIn(teams.value, id),
    handoff_assignee_id: id => id && nameIn(people.value, id),
  };
  // The lists only matter when the agent does not read the whole base, and the
  // old text only when the version still has one.
  const isShown = (field, config) => {
    if (field === 'knowledge') return Boolean(config.knowledge);
    if (field === 'web_search_provider') return config.web_search !== 'off';
    // The voice only matters when the agent answers in audio.
    if (['voice_provider', 'voice_id', 'voice_speed'].includes(field)) {
      return Boolean(config.voice_reply) && config.voice_reply !== 'off';
    }
    // Each model only matters when the agent creates that kind.
    if (field === 'image_model') return createsImages(config.media_creation);
    if (field === 'video_model') return createsVideos(config.media_creation);
    // Only with a schedule: an agent that always answers is never closed.
    if (field === 'closed_on_holidays' || field === 'out_of_hours_message') {
      return Array.isArray(config.schedule);
    }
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
