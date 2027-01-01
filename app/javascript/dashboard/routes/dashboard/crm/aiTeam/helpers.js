// Equipe de IA: the Central de IA and its agents.

export const ROUTES = {
  CENTRAL: 'crm_ai_team',
  SETTINGS: 'crm_ai_team_settings',
  // How the Relacionamento replies to the comments of the posts (the name of
  // the route is from when it was the comment agent of the AI agents).
  RELATIONSHIP: 'crm_ai_comment_agent',
};

export const AI_TEAM_ROUTE_NAMES = Object.values(ROUTES);

// The Curador and the Treinador are set up inside the Cérebro, the page of what
// they feed, and the Auditor ("Avaliar") on Avaliações, where its scores show.
// Route names as strings: the helpers of those screens import this file.
export const BRAIN_ROUTE = 'crm_ai_knowledge';
export const RATINGS_ROUTE = 'activity_log_ratings';

// ?configurar= opens the setup on either page.
export const AUDITOR_SETUP_QUERY = 'auditor';
export const auditorSetupRoute = () => ({
  name: RATINGS_ROUTE,
  query: { configurar: AUDITOR_SETUP_QUERY },
});

export const CURATOR_SETUP_QUERY = 'curator';
// parte: the tab of the dialog (?aba= is the tab of the Cérebro page).
export const curatorSetupRoute = parte => ({
  name: BRAIN_ROUTE,
  query: { configurar: CURATOR_SETUP_QUERY, ...(parte && { parte }) },
});

// The tabs of that dialog and their names in the address (&parte=analisar).
export const CURATOR_TABS = ['general', 'analyze', 'learn', 'about'];
const CURATOR_TAB_QUERIES = {
  geral: 'general',
  analisar: 'analyze',
  aprender: 'learn',
  'como-funciona': 'about',
};
export const ANALYZE_TAB_QUERY = 'analisar';
export const curatorTabOf = (query = {}) =>
  CURATOR_TAB_QUERIES[query.parte] || 'general';

// Where a link made for the settings of the Equipe de IA goes now:
// ?configurar=curator|auditor, with the tab in ?aba=. Null when it asks for
// neither.
export const movedSetupOf = ({ configurar, aba } = {}) => {
  const isAuditor = configurar === AUDITOR_SETUP_QUERY;
  if (!isAuditor && configurar !== CURATOR_SETUP_QUERY) return null;
  if (aba === 'avaliar' || (isAuditor && !aba)) return auditorSetupRoute();
  return curatorSetupRoute(CURATOR_TAB_QUERIES[aba] ? aba : undefined);
};

// The agents that stay on the settings of the Equipe de IA, by area.
export const AGENT_GROUPS = [
  { key: 'GENERAL', kinds: ['coordinator'] },
  { key: 'SALES', kinds: ['prospector', 'qualifier'] },
  { key: 'SERVICE', kinds: ['supervisor', 'builder'] },
  { key: 'DATA', kinds: ['analyst', 'organizer'] },
];

// The order of the agents on every screen.
export const AGENT_KINDS = [
  'coordinator',
  'analyst',
  'prospector',
  'qualifier',
  'supervisor',
  'organizer',
  'trainer',
  'curator',
  'builder',
  'auditor',
];

export const AUTONOMIES = ['suggest', 'limited', 'auto'];

export const ACTIVITY_KINDS = [
  'answer',
  'proposal',
  'action',
  'note',
  'schedule',
  'settings',
];
export const ACTIVITY_STATUSES = [
  'done',
  'proposed',
  'approved',
  'rejected',
  'failed',
  'blocked',
];

// i18n key of a value of the API (analyst → ANALYST). Unknown values give ''.
export const keyOf = (value, known) =>
  known.includes(value) ? String(value).toUpperCase() : '';

// Name of an agent: the agents of the team plus the @IA assistant.
// Parts that answer in the Central as another agent: the Treinador is part of
// the Curador, Auditor e Treinador, so its old chats and logs show that name.
export const CHAT_HOSTS = { trainer: 'curator' };

export const agentNameKey = kind => {
  if (kind === 'assistant') return 'CRM_AI_TEAM.AGENTS.ASSISTANT.NAME';
  const key = keyOf(CHAT_HOSTS[kind] || kind, AGENT_KINDS);
  return key ? `CRM_AI_TEAM.AGENTS.${key}.NAME` : '';
};

// Who may ask an agent, from the permission of the catalog.
const WHO = {
  report_manage: 'REPORT_MANAGE',
  contact_edit: 'CONTACT_EDIT',
  'contact_view,contact_edit': 'CONTACT_VIEW_EDIT',
  attendance_view: 'ATTENDANCE_VIEW',
  ai_agent_manage: 'AI_AGENT_MANAGE',
  administrator: 'ADMINISTRATOR',
};
export const whoKey = permission =>
  `CRM_AI_TEAM.SETTINGS.WHO_OPTIONS.${WHO[permission] || 'ADMINISTRATOR'}`;

// Screens with a reply box or send buttons at the bottom: the floating button
// becomes a small tab on the right edge there, so it covers nothing.
export const CONVERSATION_ROUTES = [
  'inbox_conversation',
  'webmail_conversation',
  'webmail_thread',
  'webmail_label_thread',
  'webmail_compose',
  'conversation_through_inbox',
  'conversations_through_label',
  'team_conversations_through_label',
  'conversations_through_folders',
  'conversation_through_mentions',
  'conversation_through_unattended',
  'conversation_through_whatsapp_window',
  'conversation_through_waiting',
  'conversation_through_groups',
  'conversation_through_participating',
  'call_conversation',
  'inbox_view_conversation',
];

// A reading the Curador de conhecimento was asked for: while it runs, the chat
// shows how far it got (read of requested) and reads the chat again.
export const learningRunsOf = actions =>
  (actions || []).filter(
    action => action?.type === 'learning_run' && action.run_id
  );
export const isLearning = messages =>
  (messages || []).some(message =>
    learningRunsOf(message.actions).some(run => run.state === 'running')
  );
// Adds the reading an approval started to the buttons of its proposal.
export const addLearningRun = (actions, runId) =>
  !runId || learningRunsOf(actions).some(action => action.run_id === runId)
    ? actions || []
    : [
        ...(actions || []),
        { type: 'learning_run', run_id: runId, state: 'running' },
      ];

// The newest first, then by id (a thread with no message yet goes by creation).
export const sortThreads = threads =>
  [...threads].sort(
    (a, b) =>
      (b.last_message_at || b.created_at || 0) -
        (a.last_message_at || a.created_at || 0) || b.id - a.id
  );

// Puts a thread on top of the list, replacing its older copy.
export const upsertThread = (threads, thread) =>
  sortThreads([
    { ...thread, messages: undefined },
    ...threads.filter(item => item.id !== thread.id),
  ]).map(({ messages, ...rest }) => rest);

// Adds messages to a list without repeating one (the API returns the question
// and the answer of each ask).
export const mergeMessages = (current, incoming) => {
  const ids = new Set(current.map(message => message.id));
  return [...current, ...incoming.filter(message => !ids.has(message.id))];
};

// The buttons that decide a proposal of an agent (e.g. "Criar os 12 leads").
export const DECISION_ACTIONS = ['approve', 'reject'];

// A button of an answer the screen knows how to run.
export const isKnownAction = action => {
  if (!action) return false;
  if (action.type === 'link') return Boolean(action.route);
  if (action.type === 'schedule') return Boolean(action.prompt);
  if (action.type === 'list') return Array.isArray(action.items);
  // The fields of an AI agent the Criador de agentes proposes, before and after.
  if (action.type === 'changes') return Array.isArray(action.items);
  // A next request to an agent (e.g. "Preparar primeiro contato").
  if (action.type === 'ask') return Boolean(action.prompt);
  if (DECISION_ACTIONS.includes(action.type))
    return Boolean(action.activity_id);
  return false;
};

// The decision already taken on the proposal of a message ('approved',
// 'rejected' or '' while it waits).
export const decisionOf = actions =>
  (actions || []).find(
    action => DECISION_ACTIONS.includes(action?.type) && action.decision
  )?.decision || '';

// Marks the decision on the buttons of a proposal, as the API saves them.
export const markDecision = (actions, activityId, decision) =>
  (actions || []).map(action =>
    action?.activity_id === activityId ? { ...action, decision } : action
  );

// One line of a lead of a proposal: phone, site and address (the Prospector).
export const leadDetails = lead =>
  [lead?.phone, lead?.website, lead?.address].filter(Boolean).join(' · ');

// What the Qualificador found on a lead ("Nota 72/100 · Quente · ..."), or ''.
export const leadNote = lead => lead?.note || '';

// What the chat shows once a proposal is decided: the text the agent wrote
// for that decision, else '' (the screen uses its own).
export const decisionLabel = (actions, decision) => {
  const type = decision === 'approved' ? 'approve' : 'reject';
  return (
    (actions || []).find(action => action?.type === type)?.done_label || ''
  );
};
// The second line of an item of a list: its own detail (a conversation, a
// contact, a card) or, for a company of the Prospector, phone, site and address.
export const itemDetails = item => item?.detail || leadDetails(item);

// The lists of an answer (the Organizador sends up to three), each with its
// place among the buttons, so each opens on its own.
export const listsOf = actions =>
  (actions || []).flatMap((action, index) =>
    action?.type === 'list' && Array.isArray(action.items)
      ? [{ ...action, index }]
      : []
  );

export const apiError = (error, fallback) =>
  error?.response?.data?.message || error?.response?.data?.error || fallback;

// What a reading of "Analisar período" does. only: 'learn', 'evaluate' or blank (both);
// pending: whether it also looks for what is left to do.
export const workLabel = (t, { only, pending }) => {
  if (only === 'learn')
    return pending
      ? t('CRM_AI_TEAM.CURATOR.LEARN_AND_PENDING')
      : t('CRM_AI_TEAM.CURATOR.LEARN');
  if (only === 'evaluate')
    return pending
      ? t('CRM_AI_TEAM.CURATOR.EVALUATE_AND_PENDING')
      : t('CRM_AI_TEAM.CURATOR.EVALUATE');
  return pending
    ? t('CRM_AI_TEAM.CURATOR.ALL_WORK')
    : t('CRM_AI_TEAM.CURATOR.LEARN_AND_EVALUATE');
};

// An answer without the Markdown marks, to be read aloud.
export const plainText = content =>
  String(content || '')
    .replace(/\[([^\]]*)\]\([^)]*\)/g, '$1')
    .replace(/\\(?=[!-/:-@[-`{-~])/g, '')
    .replace(/[*_`#>|]/g, '')
    .replace(/[ \t]+/g, ' ')
    .trim();

// Text written by an AI can carry an address taken from what it read, and an
// image is fetched as soon as the screen opens. Its HTML keeps every image as a
// link, which only opens when tapped. The parsed document loads nothing.
export const imagesAsLinks = html => {
  const doc = new DOMParser().parseFromString(html, 'text/html');
  doc.querySelectorAll('img').forEach(image => {
    const address = image.getAttribute('src') || '';
    const label = image.getAttribute('alt') || address;
    // Inside a link already: only the words, one link cannot hold another.
    if (image.closest('a')) {
      image.replaceWith(label);
      return;
    }
    const link = doc.createElement('a');
    link.setAttribute('href', address);
    link.setAttribute('target', '_blank');
    link.setAttribute('rel', 'noreferrer noopener nofollow');
    link.className = 'link [overflow-wrap:anywhere]';
    link.textContent = label;
    image.replaceWith(link);
  });
  return doc.body.innerHTML;
};
