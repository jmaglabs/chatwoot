import {
  ACCOUNT_AI,
  choiceProviders,
  providerReady,
  resolvedChoice,
} from '../../settings/crmAi/helpers';

export const ROUTES = {
  INDEX: 'crm_ai_agents_index',
  ORG: 'crm_ai_org',
  STORE: 'crm_ai_agents_store',
  DELIVERIES: 'crm_ai_deliveries',
  ROUTINES: 'crm_ai_routines',
  NEW: 'crm_ai_agents_new',
  EDIT: 'crm_ai_agents_edit',
  // How the AI replies to the comments of the posts: a page of the Equipe de IA
  // (the Relacionamento).
  COMMENT_AGENT: 'crm_ai_comment_agent',
  KNOWLEDGE: 'crm_ai_knowledge',
  MEMORY: 'crm_ai_memory',
  ACTIVITY: 'crm_ai_activity',
  AUDIT: 'crm_ai_audit',
  AUDIT_CONVERSATIONS: 'crm_ai_audit_conversations',
  HISTORY: 'crm_ai_history',
  USAGE: 'crm_ai_usage',
  RUNS: 'crm_ai_runs',
  ROUTERS: 'crm_ai_routers_index',
  ROUTER_NEW: 'crm_ai_routers_new',
  ROUTER_EDIT: 'crm_ai_routers_edit',
  TOOLS: 'crm_ai_tools_index',
  TOOL_NEW: 'crm_ai_tools_new',
  TOOL_EDIT: 'crm_ai_tools_edit',
  SETUP: 'crm_setup',
  SETUP_GUIDE: 'crm_setup_guide',
};

// Screens of the "Agentes de IA" menu item: the list and the agent form. The
// knowledge and the AI use have their own items.
export const AGENT_ROUTE_NAMES = [ROUTES.INDEX, ROUTES.NEW, ROUTES.EDIT];
export const ROUTER_ROUTE_NAMES = [
  ROUTES.ROUTERS,
  ROUTES.ROUTER_NEW,
  ROUTES.ROUTER_EDIT,
];

// The page of the "Conhecimento da IA" menu item, on any of its tabs, and the
// old address of the company memory.
export const KNOWLEDGE_ROUTE_NAMES = [ROUTES.KNOWLEDGE, ROUTES.MEMORY];

export const TOOL_ROUTE_NAMES = [
  ROUTES.TOOLS,
  ROUTES.TOOL_NEW,
  ROUTES.TOOL_EDIT,
];

export const AI_SETTINGS_ROUTE = 'settings_ai';

// Web search of one agent: Sim, Não or the account default.
export const WEB_SEARCH_CHOICES = ['account', 'on', 'off'];

// Respostas em áudio (Crm::Ai::Voice): 'off', when the customer sent an audio,
// or always. Speed 1 is saved as null (normal).
export const VOICE_MODES = ['off', 'when_audio', 'always'];
export const VOICE_SPEEDS = [0.7, 0.8, 0.9, 1, 1.1, 1.2];

// Imagens e vídeos (Crm::Ai::MediaCreation): off by default; each mode needs
// its OpenRouter model.
export const MEDIA_MODES = ['off', 'images', 'images_and_videos'];
export const createsImages = mode =>
  ['images', 'images_and_videos'].includes(mode);
export const createsVideos = mode => mode === 'images_and_videos';
// One voice service of the CRM AI settings endpoint: its default voice (null:
// the agent must choose one) and whether it has a speed setting.
export const voiceProviderInfo = (aiSettings, id) =>
  (aiSettings?.voice?.providers || []).find(item => item.id === id) || null;
// Voice services with a usable key in Configurações da IA.
export const readyVoiceProviders = aiSettings =>
  (aiSettings?.voice?.providers || [])
    .filter(item => item.ready)
    .map(item => item.id);

// Conhecimento da IA: one page, two tabs. The open tab is in the address
// (?aba=), so a link can open either one.
export const KNOWLEDGE_TABS = {
  ALL: 'tudo',
  BASE: 'base',
  MEMORY: 'memoria',
  REVIEW: 'aprovar',
};
export const knowledgeTab = query =>
  Object.values(KNOWLEDGE_TABS).includes(query?.aba)
    ? query.aba
    : KNOWLEDGE_TABS.ALL;

// The Cérebro is a map or a list (?visao=). The person's choice is kept in the
// browser; an address that names a part of the list opens the list.
export const KNOWLEDGE_VIEWS = { MAP: 'mapa', LIST: 'lista' };
export const KNOWLEDGE_VIEW_STORAGE_KEY = 'crm_brain_view';
export const knowledgeView = (query, chosen) => {
  const views = Object.values(KNOWLEDGE_VIEWS);
  if (views.includes(query?.visao)) return query.visao;
  if (knowledgeTab(query) !== KNOWLEDGE_TABS.ALL) return KNOWLEDGE_VIEWS.LIST;
  return views.includes(chosen) ? chosen : KNOWLEDGE_VIEWS.MAP;
};

// Uso e auditoria da IA: one page, one row of tabs (?aba=), in this order.
// - Resumo do dia: the audit report of a day and the evolution of the scores.
// - Conversas: the conversations from a day on and their audit, to audit by
//   hand the ones without one.
// - Execuções: what the AI did with customer messages and, with the Tipo
//   filter (?ver=), the work it did in the background.
// - Histórico: what the AI passed to the team and is over.
// - Custos: what the AI spent and the optional monthly limit.
// How the audit runs (on or off, criteria, limits) is set on top of Avaliações
// (?configurar=1 goes there). The old addresses /ai-runs, /ai-usage, /ai-audit
// and /ai-history, and the old tabs, open the right place.
export const ACTIVITY_TABS = {
  SUMMARY: 'resumo',
  CONVERSATIONS: 'conversas',
  RUNS: 'execucoes',
  HISTORY: 'historico',
  COSTS: 'custos',
};
// Tipo filter of Execuções.
export const RUN_VIEWS = { MESSAGES: 'mensagens', BACKGROUND: 'segundo-plano' };
// Tabs of before, and where they are now (their other filters are kept).
export const OLD_ACTIVITY_TABS = {
  relatorio: { aba: ACTIVITY_TABS.SUMMARY },
  evolucao: { aba: ACTIVITY_TABS.SUMMARY },
  criterios: { aba: ACTIVITY_TABS.SUMMARY, configurar: '1' },
  'segundo-plano': { aba: ACTIVITY_TABS.RUNS, ver: RUN_VIEWS.BACKGROUND },
};
export const activityTab = query =>
  Object.values(ACTIVITY_TABS).includes(query?.aba)
    ? query.aba
    : ACTIVITY_TABS.SUMMARY;
// The address of the page with its tab: an old tab becomes the new one.
export const activityQuery = query => {
  const old = OLD_ACTIVITY_TABS[query?.aba];
  if (old) return { ...query, ...old };
  return { ...query, aba: activityTab(query) };
};
export const runView = query =>
  query?.ver === RUN_VIEWS.BACKGROUND
    ? RUN_VIEWS.BACKGROUND
    : RUN_VIEWS.MESSAGES;

// The AI agents page used to have tabs (?tab=). Each one is a page now, and
// the old addresses still open the right one.
export const OLD_TAB_ROUTES = {
  knowledge: ROUTES.KNOWLEDGE,
  costs: ROUTES.USAGE,
  handoffs: 'crm_attendance',
  provider: AI_SETTINGS_ROUTE,
};

export const LIMITS = {
  NAME: 80,
  INSTRUCTIONS: 8000,
  HANDOFF_MESSAGE: 1000,
  ROUTING_DESCRIPTION: 500,
  OUT_OF_HOURS_MESSAGE: 1000,
  FILTER_ITEMS: 20,
  KEYWORD: 60,
};

// Order shown in the form. Handoff is always on; the other actions start off
// and each agent gets only the ones an admin ticks.
export const CAPABILITIES = [
  'handoff',
  'move_card',
  'open_case',
  'schedule_followup',
  'create_reminder',
  'add_label',
];
export const FIXED_CAPABILITIES = ['handoff'];
export const ACTIVE_CAPABILITIES = [...CAPABILITIES];

const CHANNEL_NAMES = {
  'Channel::WebWidget': 'Website',
  'Channel::Api': 'API',
  'Channel::Whatsapp': 'WhatsApp',
  'Channel::TwilioSms': 'Twilio',
  'Channel::FacebookPage': 'Messenger',
  'Channel::Instagram': 'Instagram',
  'Channel::Telegram': 'Telegram',
  'Channel::Line': 'LINE',
  'Channel::Email': 'Email',
  'Channel::Sms': 'SMS',
  'Channel::Tiktok': 'TikTok',
  'Channel::TwilioVoice': 'Ligações (Twilio)',
};

export const channelName = channelType =>
  CHANNEL_NAMES[channelType] || (channelType || '').replace('Channel::', '');

// When the agent answers: null is always; else 7 days, Sunday first, each null
// (closed) or { start, end } in HH:MM. The API shows a closed day as {}.
export const DAYS = 7;
export const DEFAULT_SHIFT = { start: '08:00', end: '18:00' };
const isShift = day => Boolean(day?.start && day?.end);
export const normalizeSchedule = schedule =>
  Array.isArray(schedule) && schedule.length === DAYS
    ? schedule.map(day =>
        isShift(day) ? { start: day.start, end: day.end } : null
      )
    : null;
// Monday to Friday, the usual opening hours.
export const defaultSchedule = () =>
  Array.from({ length: DAYS }, (_, day) =>
    day === 0 || day === 6 ? null : { ...DEFAULT_SHIFT }
  );
// A shift whose end is not after its start ends the next day; 00:00 to 00:00
// is the whole day.
export const isWholeDay = day => day?.start === '00:00' && day?.end === '00:00';
export const endsNextDay = day =>
  isShift(day) && !isWholeDay(day) && day.end <= day.start;

// Which new conversations the agent takes. An empty list does not filter.
export const FILTER_LISTS = [
  'keywords',
  'include_labels',
  'exclude_labels',
  'include_funnel_ids',
  'exclude_funnel_ids',
];
export const emptyFilters = () =>
  Object.fromEntries(FILTER_LISTS.map(list => [list, []]));
export const normalizeFilters = filters =>
  Object.fromEntries(
    FILTER_LISTS.map(list => [list, [...(filters?.[list] || [])]])
  );
export const hasFilters = filters =>
  FILTER_LISTS.some(list => filters?.[list]?.length);

// Colleagues one agent may ask (the server has the same limit).
export const MAX_CONSULT_AGENTS = 10;

export const emptyAgent = () => ({
  name: '',
  provider: '',
  model: '',
  routing_description: '',
  route_agent_ids: [],
  consult_agent_ids: [],
  // What the server gives a new agent.
  action_autonomy: 'ask',
  instructions: '',
  knowledge_scope: 'all',
  knowledge_item_ids: [],
  knowledge_file_ids: [],
  capabilities: ['handoff'],
  handoff_team_id: null,
  handoff_assignee_id: null,
  handoff_message: '',
  hear_audio: false,
  see_images: false,
  read_pdfs: false,
  see_videos: false,
  schedule: null,
  closed_on_holidays: false,
  out_of_hours_message: '',
  filters: emptyFilters(),
  tool_choices: [],
  // 'account' follows the account default; 'on' and 'off' decide here.
  web_search: 'account',
  // '' = the service the account chose.
  web_search_provider: '',
  voice_reply: 'off',
  voice_provider: '',
  voice_id: '',
  voice_speed: 1,
  media_creation: 'off',
  image_model: '',
  video_model: '',
});

export const formFromAgent = agent => ({
  ...emptyAgent(),
  ...Object.fromEntries(
    Object.keys(emptyAgent()).map(key => [key, agent[key] ?? emptyAgent()[key]])
  ),
  route_agent_ids: [...(agent.route_agent_ids || [])],
  consult_agent_ids: [...(agent.consult_agent_ids || [])],
  knowledge_item_ids: [...(agent.knowledge_item_ids || [])],
  knowledge_file_ids: [...(agent.knowledge_file_ids || [])],
  capabilities: [...(agent.capabilities || ['handoff'])],
  schedule: normalizeSchedule(agent.schedule),
  filters: normalizeFilters(agent.filters),
  tool_choices: (agent.tool_choices || []).map(choice => ({ ...choice })),
});

// The form opens with the draft when there is one, else with what is published.
export const formToEdit = agent =>
  formFromAgent({ ...agent, ...(agent.draft?.config || {}) });

export const idOrNull = value =>
  value === '' || value === null || value === undefined ? null : Number(value);

// The whole base keeps no list; the ticks stay on the form in case the person
// goes back to them.
const sortedIds = ids => [...ids].sort((a, b) => a - b);
const knowledgeChoice = form => {
  const isChosen = form.knowledge_scope === 'selected';
  return {
    knowledge_scope: isChosen ? 'selected' : 'all',
    knowledge_item_ids: isChosen ? sortedIds(form.knowledge_item_ids) : [],
    knowledge_file_ids: isChosen ? sortedIds(form.knowledge_file_ids) : [],
  };
};

// Only what was chosen, and nothing is: when publishing it is a mistake; in a
// published agent it means that everything chosen was deleted.
export const lacksKnowledge = agent =>
  agent.knowledge_scope === 'selected' &&
  !agent.knowledge_item_ids?.length &&
  !agent.knowledge_file_ids?.length;

const voiceChoice = form => {
  const speed = Number(form.voice_speed);
  return {
    voice_reply: VOICE_MODES.includes(form.voice_reply)
      ? form.voice_reply
      : 'off',
    voice_provider: form.voice_provider || null,
    voice_id: (form.voice_id || '').trim() || null,
    voice_speed: !speed || speed === 1 ? null : speed,
  };
};

// The models stay saved when it is turned off, like the voice.
const mediaChoice = form => ({
  media_creation: MEDIA_MODES.includes(form.media_creation)
    ? form.media_creation
    : 'off',
  image_model: (form.image_model || '').trim() || null,
  video_model: (form.video_model || '').trim() || null,
});

// What a draft, a version and a test hold. The on/off switch is not part of it,
// and the inboxes are in the settings of each inbox.
export const buildConfig = form => ({
  name: form.name.trim(),
  provider: form.provider || null,
  model: (form.model || '').trim() || null,
  routing_description: (form.routing_description || '').trim(),
  instructions: form.instructions,
  ...knowledgeChoice(form),
  route_agent_ids: [...form.route_agent_ids],
  consult_agent_ids: sortedIds(form.consult_agent_ids || []),
  action_autonomy: form.action_autonomy === 'auto' ? 'auto' : 'ask',
  capabilities: form.capabilities.filter(item =>
    ACTIVE_CAPABILITIES.includes(item)
  ),
  handoff_team_id: idOrNull(form.handoff_team_id),
  handoff_assignee_id: idOrNull(form.handoff_assignee_id),
  handoff_message: form.handoff_message.trim(),
  hear_audio: Boolean(form.hear_audio),
  see_images: Boolean(form.see_images),
  read_pdfs: Boolean(form.read_pdfs),
  see_videos: Boolean(form.see_videos),
  schedule: form.schedule
    ? form.schedule.map(day => (isShift(day) ? { ...day } : {}))
    : null,
  closed_on_holidays: Boolean(form.closed_on_holidays),
  out_of_hours_message: (form.out_of_hours_message || '').trim(),
  filters: normalizeFilters(form.filters),
  tool_choices: [...(form.tool_choices || [])]
    .map(choice => ({ tool_id: choice.tool_id, mode: choice.mode }))
    .sort((a, b) => a.tool_id - b.tool_id),
  web_search: WEB_SEARCH_CHOICES.includes(form.web_search)
    ? form.web_search
    : 'account',
  web_search_provider: form.web_search_provider || null,
  ...voiceChoice(form),
  ...mediaChoice(form),
});

const providersWithKey = data =>
  (choiceProviders(data) || []).filter(providerReady).map(item => item.id);

// A new agent starts with the provider and model the account chose as
// default, when that key is still there; without a default, with the main AI.
export const withAgentDefaults = (form, aiSettings) => {
  const settings = aiSettings?.settings;
  if (form.provider || !settings) return form;
  const provider = settings.default_agent_provider || ACCOUNT_AI;
  const model = settings.default_agent_model || '';
  const isReady = providersWithKey(aiSettings).includes(provider);
  if (!isReady || (!model && provider !== ACCOUNT_AI)) return form;
  return { ...form, provider, model };
};

// Whether the agent searches the web with this choice, and why it cannot.
// Returns { searches, problem } where problem is 'ACCOUNT_OFF', 'NO_SERVICE' or null.
export const webSearchState = (form, aiSettings) => {
  const settings = aiSettings?.settings;
  if (!settings) return { searches: false, problem: null };
  const choice = form.web_search || 'account';
  const wants =
    choice === 'on' || (choice === 'account' && settings.web_search_default);
  if (!wants) return { searches: false, problem: null };
  if (settings.web_search_allowed === false) {
    return { searches: false, problem: 'ACCOUNT_OFF' };
  }
  const usable = (aiSettings.web_search?.providers || []).some(
    item => item.key_present && item.enabled
  );
  return usable
    ? { searches: true, problem: null }
    : { searches: false, problem: 'NO_SERVICE' };
};

// What is missing in the provider and model of an agent: 'NO_KEY', 'PROVIDER',
// 'MODEL' or null. Both are required, but an agent whose key was removed can
// still save its other fields while that choice stays as it was.
export const providerChoiceProblem = (form, saved, data) => {
  const ready = providersWithKey(data);
  const unchanged =
    saved && form.provider === saved.provider && form.model === saved.model;
  if (unchanged && !ready.includes(form.provider)) return null;
  if (data && !ready.length) return 'NO_KEY';
  if (!form.provider) return 'PROVIDER';
  if (form.provider === ACCOUNT_AI) return null;
  return (form.model || '').trim() ? null : 'MODEL';
};

// Options turned on that the provider or the model of the agent is known to
// refuse. providers: the ones of the CRM AI settings endpoint. catalogModels:
// the list of OpenRouter models (openrouterModels.js), for a provider with a
// catalog; a model out of the list is not refused (unknown).
export const refusedMedia = (form, providers, catalogModels = []) => {
  const choice = resolvedChoice(form, providers);
  const provider = (providers || []).find(item => item.id === choice.provider);
  if (!provider) return [];
  const model = (choice.model || '').trim();
  const isListed = list => (list || []).includes(model);
  const listed = provider.catalog
    ? (catalogModels || []).find(item => item.id === model)
    : null;
  // A video is shown to the model as pictures of it.
  const takesNoPictures =
    isListed(provider.models_without_images) || listed?.images === false;
  const refuses = {
    hear_audio:
      provider.takes_audio === false || isListed(provider.models_without_audio),
    see_images: takesNoPictures,
    see_videos: takesNoPictures,
  };
  return Object.keys(refuses).filter(field => form[field] && refuses[field]);
};

// Why AI agents cannot answer yet, from the CRM AI settings endpoint, or null.
// DISABLED only happens when support paused AI for the account (no UI switch).
// The monthly limit is optional, so no limit is not a problem.
export const setupProblem = data => {
  if (!data) return null;
  if (!data.settings?.enabled) return 'DISABLED';
  if (!data.provider_status?.configured) return 'NO_KEY';
  return null;
};

// A list of ids with `id` added or removed.
export const toggledIds = (ids, id, checked) =>
  checked
    ? [...new Set([...(ids || []), id])]
    : (ids || []).filter(item => item !== id);

// For searches that ignore case and accents.
export const normalizeText = text =>
  (text || '')
    .toLowerCase()
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '');

export const apiErrorMessage = (error, fallback) =>
  error?.response?.data?.message || fallback;

// Versions and tests of an agent.
export const formatDate = (date, locale) =>
  date
    ? new Intl.DateTimeFormat(locale.replace('_', '-'), {
        dateStyle: 'short',
        timeStyle: 'short',
      }).format(new Date(date))
    : '';

// Accesses that let an external AI configure the agents by MCP. Reading is
// always allowed; testing spends the AI limit and publishing reaches customers,
// so both start off.
export const MCP_SECTION_ID = 'external-ai';
// The accesses live in Settings > Integrations > API e MCP.
export const MCP_ROUTE = 'settings_integrations_api_mcp';
export const MCP_DEFAULT_PERMISSIONS = {
  can_save_drafts: true,
  can_write_articles: true,
  can_test: false,
  can_publish: false,
};
export const MCP_PERMISSIONS = Object.keys(MCP_DEFAULT_PERMISSIONS);

// Cérebro: the subject a person files a piece of what the AI knows under, in
// the order of the screen. The same list as CrmKnowledgeSubject on the server.
export const KNOWLEDGE_SUBJECTS = [
  'company',
  'products',
  'offer',
  'sales',
  'policies',
  'support',
  'marketing',
  'numbers',
  'other',
];
export const NO_SUBJECT = 'none';

const subjectKey = record => record.subject || NO_SUBJECT;

// An empty filter takes everything; NO_SUBJECT, what nobody filed yet.
export const inSubject = (record, filter) =>
  !filter || subjectKey(record) === filter;

export const countSubjects = records =>
  records.reduce((counts, record) => {
    const key = subjectKey(record);
    counts[key] = (counts[key] || 0) + 1;
    return counts;
  }, {});
