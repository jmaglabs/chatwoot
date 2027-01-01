<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  useTemplateRef,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import { canManageAttendance } from 'dashboard/helper/replyRule';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAccountModules } from 'dashboard/composables/useAccountModules';
import { isWaitingToBeTaken } from 'dashboard/helper/pendingRule';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { ATTENDANCE_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';
import { useEmitter } from 'dashboard/composables/emitter';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAttendanceAPI from 'dashboard/api/crmAttendance';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import AttendanceTabsScroller from './AttendanceTabsScroller.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import CrmEmptyState from '../components/CrmEmptyState.vue';
import CrmBudgetAlert from '../alerts/CrmBudgetAlert.vue';
import CaseReminderSettings from '../alerts/CaseReminderSettings.vue';
import GiveBackFlow from '../alerts/GiveBackFlow.vue';
import CrmTransferDialog from './CrmTransferDialog.vue';
import AttendanceCard from './AttendanceCard.vue';
import AttendanceFilterSelect from './AttendanceFilterSelect.vue';
import { PENDING_SITUATIONS, situationLabel } from './pendingAnalysis';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import ReminderDialog from 'dashboard/components-next/ConversationReminders/ReminderDialog.vue';
import { apiErrorMessage } from '../aiAgents/helpers';
import { CASE_ROUTE } from '../supportCaseRoutes';
import { historyLocation } from './attendance.routes';
import NeedsYouDecide from '../../needsYou/components/NeedsYouDecide.vue';
import { useDecideAccess } from '../../needsYou/composables/useDecideAccess';

// "Precisa de você": the one page for what waits for the team and for who
// attends each conversation now (it replaced Atendimento, before that the
// Central de alertas and the Radar de respostas). The first tab, "Para decidir",
// has what waits for a decision (NeedsYouDecide, which asks its own
// permissions); the others are the conversations, for who attends, and each one
// answers "who has it":
// - "Fila": nobody has it, neither the AI nor a person, who waits longest first.
//   Administrators also see the AI spending alerts on top.
// - "Aguardando orientação": the AI asked for a person (it passed the conversation
//   on, or opened a case) and nobody took it yet, with a type filter.
// - "Com a IA": being answered by an AI.
// - "Minhas": only I have it (assigned to me, or with an AI alert I took).
// - "Compartilhadas": I and somebody else of the team are in it.
// - "Com a equipe": every conversation a person has (whoever it is, within what
//   the role sees), by person, team and inbox (?assignee_id, ?team_id,
//   ?inbox_id), with how many each person has on top.
// - "Pendências" (with the AI module): what the last AI analysis says still
//   needs the team (an answer, or something the team promised) in resolved and
//   snoozed conversations, never in one still being answered, the ones that
//   need an answer first, with a situation filter. The AI reads a conversation
//   minutes after it is resolved; an administrator asks for others on the
//   Cérebro screen, in "Analisar período". "Marcar como feito" takes one out.
// Being late is not a place of its own (a late conversation is always in one of the
// tabs): it is the "Espera" filter (?late=4, 24 or 48), over every tab but
// Pendências, with "Lembrar" on the cards. The tab counts say where they are.
// ?tab=late (the old "Atrasadas", /crm/radar) turns it on in the first tab that has any.
// The Histórico (handoffs given back to the AI, resolved cases) moved to Uso e
// auditoria da IA > Auditoria > Histórico; ?tab=history opens it there.
// Old /crm/attendance and /crm/alerts links redirect here with ?tab= (and
// ?type=, ?conversation=), so the bell and notifications keep working. Without
// ?tab= it opens the first tab, or the conversations asking for help when there
// is nothing to decide.
// Search (?q=): name, phone, conversation number or the customer's last
// message, in the server over every tab; the tab counts say where the matches are.
const DECIDE = 'decide';
// The tabs of the conversations, in the order of the bar.
const TABS = [
  'queue',
  'guidance',
  'mine',
  'shared',
  'automatic',
  'team',
  'pending',
];
const GUIDANCE_TYPES = ['handoff', 'case'];
const TEAM_FILTERS = ['assignee_id', 'team_id', 'inbox_id'];
const NO_TEAM_SUMMARY = { agents: [], teams: [], inboxes: [] };
const NO_TEAM_QUERY = Object.fromEntries(
  TEAM_FILTERS.map(key => [key, undefined])
);
const LATE_HOURS = [4, 24, 48];
const LATE_LINK_HOURS = 24;
// What only narrows conversations: an address with one of these is for them.
const CONVERSATION_FILTERS = ['conversation', 'q', 'late', ...TEAM_FILTERS];
const REFRESH_MS = 30000;
const SEARCH_WAIT_MS = 350;

const { t } = useI18n();
const { can, checkPermissions } = usePolicy();
const decideAccess = useDecideAccess();
const summary = useMapGetter('crmAlerts/getSummary');
const route = useRoute();
const router = useRouter();
const store = useStore();
const { isAdmin } = useAdmin();
const { askToTake, isRuleOn, partOf } = useAttendanceWindows();
const { accountScopedRoute, currentAccount } = useAccount();
const currentUserId = useMapGetter('getCurrentUserID');
const { isModuleOn } = useAccountModules();

const seesConversations = computed(() =>
  checkPermissions([...ROLES, ATTENDANCE_PERMISSIONS])
);
// Who only attends and has nothing of the others to decide does not get an
// empty first tab.
const decides = computed(
  () =>
    !seesConversations.value || Object.values(decideAccess.value).some(Boolean)
);
// Pendências comes from the AI: without the module the tab is not there.
const hasAi = computed(() => isModuleOn(FEATURE_FLAGS.AI_AGENTS));
const tabKeys = computed(() => [
  ...(decides.value ? [DECIDE] : []),
  ...(seesConversations.value
    ? TABS.filter(key => key !== 'pending' || hasAi.value)
    : []),
]);
// The tab the address asks for ('' for none: the first one).
const tabOf = query => {
  if (query?.tab === 'late') return 'queue';
  if (query?.tab) return query.tab;
  // A link with only a type of what the AI asks (?type=case) is for that tab.
  if (GUIDANCE_TYPES.includes(query?.type)) return 'guidance';
  return CONVERSATION_FILTERS.some(key => query?.[key]) ? 'queue' : '';
};
const askedTab = ref(tabOf(route?.query));
const typeFilter = ref(route?.query?.type || 'all');
const conversationFilter = ref(route?.query?.conversation || null);
// What is typed, and what the list was asked for (after a short pause).
const searchText = ref(route?.query?.q || '');
const searchQuery = ref(searchText.value.trim());
const typeCounts = ref({});
const teamFiltersOf = query =>
  Object.fromEntries(TEAM_FILTERS.map(key => [key, query?.[key] || '']));
const teamFilters = ref(teamFiltersOf(route?.query));
const teamSummary = ref(NO_TEAM_SUMMARY);
// 0: any wait.
const lateHoursOf = query => {
  const hours = Number(query?.late);
  if (LATE_HOURS.includes(hours)) return hours;
  return query?.tab === 'late' ? LATE_LINK_HOURS : 0;
};
const lateHours = ref(lateHoursOf(route?.query));
// Links to the late conversations: each one looks for the tab that has them.
const lateLinks = ref(0);
let picksLateTab = route?.query?.tab === 'late';
const reminderConversation = ref(null);
const conversations = ref([]);
const budgetAlerts = ref([]);
const counts = ref({});
const page = ref(1);
const hasMore = ref(false);
const isLoading = ref(true);
const isLoadingMore = ref(false);
const hasError = ref(false);
const busyId = ref(null);
const transferDialog = useTemplateRef('transferDialog');
const reminderDialog = useTemplateRef('reminderDialog');
const giveBackFlow = useTemplateRef('giveBackFlow');

// The account (and its modules) can load after the page.
const activeTab = computed(() =>
  tabKeys.value.includes(askedTab.value) ? askedTab.value : tabKeys.value[0]
);
const activeIndex = computed(() => tabKeys.value.indexOf(activeTab.value));
const isDecide = computed(() => activeTab.value === DECIDE);
const isTeam = computed(() => activeTab.value === 'team');
const hasTeamFilter = computed(
  () => isTeam.value && TEAM_FILTERS.some(key => teamFilters.value[key])
);

// Aguardando orientação has a type filter; Pendências a situation filter.
const typeOptions = computed(() => {
  if (activeTab.value === 'pending') return ['all', ...PENDING_SITUATIONS];
  return activeTab.value === 'guidance' ? ['all', ...GUIDANCE_TYPES] : [];
});
const activeType = computed(() =>
  typeOptions.value.includes(typeFilter.value) ? typeFilter.value : 'all'
);
const isPending = computed(() => activeTab.value === 'pending');
// Nobody waits in Pendências (it is over there), and a link to one conversation
// shows it however long it waits.
const canBeLate = computed(() => !isPending.value && !conversationFilter.value);
const isLate = computed(() => canBeLate.value && lateHours.value > 0);
const typeLabel = type => {
  if (isPending.value && type !== 'all') return situationLabel(t, type);
  if (isPending.value) return t('CRM_PENDING_ANALYSIS.FILTER.ALL');
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(`CRM_ALERTS.FILTER.${type.toUpperCase()}`);
};
// "Passou para a equipe (1)": how many there are of each kind.
const typeLabels = computed(() =>
  typeOptions.value.map(type => {
    const label = typeLabel(type);
    const count = typeCounts.value[type];
    return {
      type,
      label: Number.isInteger(count) ? `${label} (${count})` : label,
    };
  })
);

const tabs = computed(() =>
  tabKeys.value.map(key => {
    const count = key === DECIDE ? summary.value?.decide : counts.value[key];
    return {
      key,
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      label: t(`CRM_ATTENDANCE.TABS.${key.toUpperCase()}`),
      count: count > 99 ? '99+' : count,
    };
  })
);

const emptyTitle = computed(() => {
  if (searchQuery.value) {
    return t('CRM_ATTENDANCE.SEARCH.EMPTY', { query: searchQuery.value });
  }
  if (isLate.value) {
    return t('CRM_ATTENDANCE.EMPTY.LATE', { hours: lateHours.value });
  }
  return hasTeamFilter.value
    ? t('CRM_ATTENDANCE.EMPTY.TEAM_FILTERED')
    : // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      t(`CRM_ATTENDANCE.EMPTY.${activeTab.value.toUpperCase()}`);
});
const emptyHint = computed(() => {
  if (searchQuery.value) return t('CRM_ATTENDANCE.SEARCH.EMPTY_HINT');
  return isLate.value ? t('CRM_ATTENDANCE.LATE.EMPTY_HINT') : '';
});

const lateOptions = computed(() =>
  LATE_HOURS.map(hours => ({
    id: hours,
    name: t('CRM_ATTENDANCE.LATE.OVER', { hours }),
  }))
);

// The spending alerts are of the account, not of a conversation. They show on
// every tab the page can open on, so what the menu counts is in sight.
const BUDGET_TABS = [DECIDE, 'queue', 'guidance'];
const showsBudget = computed(
  () =>
    isAdmin.value &&
    BUDGET_TABS.includes(activeTab.value) &&
    !conversationFilter.value &&
    !searchQuery.value &&
    !isLate.value
);

const canTransfer = item =>
  can('conversation_assign') &&
  (activeTab.value === 'mine' ||
    isAdmin.value ||
    (item.assignee_id !== null && item.assignee_id === currentUserId.value));

// An administrator takes it from a colleague, who goes on answering together.
const canTakeOver = item =>
  isAdmin.value &&
  isRuleOn() &&
  activeTab.value === 'team' &&
  !!item.assignee_id &&
  item.assignee_id !== currentUserId.value;

// The conversation of a card, as the rest of the dashboard knows it.
const chatOf = item => ({
  id: item.id,
  inbox_id: item.inbox_id,
  status: item.status,
  meta: {
    assignee: item.assignee_id
      ? { id: item.assignee_id, name: item.assignee_name }
      : null,
    assignee_type: item.assignee_id ? 'User' : null,
    co_assignees: item.co_assignees || [],
  },
});

const mayGiveBack = item => canManageAttendance(partOf(chatOf(item)));

const conversationRoute = item =>
  accountScopedRoute('inbox_conversation', { conversation_id: item.id });

const loadBudget = async () => {
  if (!showsBudget.value) {
    budgetAlerts.value = [];
    return;
  }
  try {
    const { data } = await CrmAiAgentsAPI.getBudgetAlerts({ status: 'open' });
    budgetAlerts.value = data.payload || [];
  } catch (error) {
    // Off for the account (403) or failed: the conversations still show.
    budgetAlerts.value = [];
  }
};

// Only the latest request may change the list: an older answer (another tab,
// or a refresh overtaken by a newer one) is dropped.
let lastRequest = 0;

const fetchPage = async nextPage => {
  // "Para decidir" has no list here: the Fila is read for the counts of the tabs.
  const params = {
    tab: isDecide.value ? 'queue' : activeTab.value,
    page: nextPage,
  };
  if (activeType.value !== 'all') params.type = activeType.value;
  if (conversationFilter.value)
    params.conversationId = conversationFilter.value;
  else if (searchQuery.value) params.q = searchQuery.value;
  if (isLate.value) params.late = lateHours.value;
  if (isTeam.value) {
    params.assigneeId = teamFilters.value.assignee_id;
    params.teamId = teamFilters.value.team_id;
    params.inboxId = teamFilters.value.inbox_id;
  }
  const { data } = await CrmAttendanceAPI.list(params);
  const payload = data.payload || [];
  return {
    payload,
    counts: data.meta?.counts,
    typeCounts: data.meta?.type_counts,
    team: data.meta?.team,
    more: payload.length === (data.meta?.per_page || 25),
  };
};

// The choices stay in the address, so a link (or a reload) opens the same view.
const replaceQuery = changes => {
  const query = { ...(route?.query || {}), ...changes };
  Object.keys(query).forEach(key => {
    if (query[key] === undefined || query[key] === null) delete query[key];
  });
  router.replace({ query });
};

// Opened with nothing to decide and conversations asking for help: straight to
// them.
let isOpen = true;
const openAskingForHelp = () => {
  const waiting = summary.value?.guidance && !summary.value.decide;
  if (!isOpen || askedTab.value || !waiting) return false;
  askedTab.value = 'guidance';
  replaceQuery({ tab: 'guidance' });
  return true;
};
// Opened by its address, the numbers may still be on the way.
const openAskingForHelpLater = async () => {
  await store.dispatch('crmAlerts/fetchSummary');
  openAskingForHelp();
};
if (!askedTab.value && seesConversations.value && !openAskingForHelp()) {
  openAskingForHelpLater();
}

const selectTab = tab => {
  if (tab.key === activeTab.value) return;
  picksLateTab = false;
  askedTab.value = tab.key;
  typeFilter.value = 'all';
  teamFilters.value = teamFiltersOf({});
  replaceQuery({ tab: tab.key, type: undefined, ...NO_TEAM_QUERY });
};

const selectLate = value => {
  lateHours.value = Number(value) || 0;
  replaceQuery({ late: lateHours.value || undefined });
};

// A link to the late conversations opens the first tab that has any (the list of
// another one was just read, so it is not shown), or stays on the Fila.
const openLateTab = () => {
  if (!picksLateTab) return false;
  picksLateTab = false;
  const key =
    TABS.find(item => item !== 'pending' && counts.value[item] > 0) || 'queue';
  replaceQuery({ tab: key, late: lateHours.value });
  if (key === activeTab.value) return false;
  askedTab.value = key;
  return true;
};

const load = async ({ quiet = false, more = false } = {}) => {
  if (!seesConversations.value) return;
  lastRequest += 1;
  const request = lastRequest;
  const nextPage = more ? page.value + 1 : 1;
  if (more) isLoadingMore.value = true;
  else if (!quiet) isLoading.value = true;
  if (!more) hasError.value = false;
  try {
    const [result] = await Promise.all([
      fetchPage(nextPage),
      more ? null : loadBudget(),
    ]);
    if (request !== lastRequest) return;
    if (result.counts) counts.value = result.counts;
    if (openLateTab()) return;
    if (!more) typeCounts.value = result.typeCounts || {};
    if (!more) teamSummary.value = result.team || NO_TEAM_SUMMARY;
    conversations.value = more
      ? [...conversations.value, ...result.payload]
      : result.payload;
    page.value = nextPage;
    hasMore.value = result.more;
  } catch (error) {
    if (request !== lastRequest) return;
    if (more) useAlert(t('CRM_ATTENDANCE.LOAD_ERROR'));
    else if (!quiet) hasError.value = true;
  } finally {
    if (request === lastRequest) {
      isLoading.value = false;
      isLoadingMore.value = false;
    }
  }
};

// A quiet refresh keeps extra pages the person loaded: it only runs while
// the first page is on screen.
const refresh = () => {
  if (page.value === 1 && busyId.value === null) load({ quiet: true });
};

// "Atualizar" of "Para decidir": every group is read anew.
const decideRound = ref(0);
const readDecideAgain = () => {
  decideRound.value += 1;
  store.dispatch('crmAlerts/fetchSummary');
  load({ quiet: true });
};

const refreshAlerts = () => {
  store.dispatch('crmAlerts/fetchSummary');
  refresh();
};

// "Assumir" takes the open handoff (the AI stays quiet and the conversation
// opens), else the open case (its page opens), else the conversation.
const TAKES = {
  handoff: {
    request: target => CrmAiAgentsAPI.acknowledgeHandoff(target.alert.id),
    message: 'CRM_ALERTS.ATTENDED',
    route: (item, target) =>
      accountScopedRoute('inbox_conversation', {
        conversation_id: target.alert.conversation_id || item.id,
      }),
  },
  case: {
    request: target => SupportCasesAPI.acknowledge(target.alert.id),
    message: 'CRM_ALERTS.CASE_TAKEN',
    route: (item, target) =>
      accountScopedRoute(CASE_ROUTE, { caseId: target.alert.id }),
  },
  conversation: {
    request: (target, item) =>
      CrmAttendanceAPI.take(item.id, { takeOver: canTakeOver(item) }),
    message: 'CRM_ATTENDANCE.TAKEN',
    route: item => conversationRoute(item),
  },
};

const takeNow = async (item, target) => {
  const action = TAKES[target.kind];
  busyId.value = item.id;
  try {
    await action.request(target, item);
    if (target.kind !== 'conversation')
      store.dispatch('crmAlerts/fetchSummary');
    useAlert(t(action.message));
    router.push(action.route(item, target));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_ATTENDANCE.ERROR')));
    busyId.value = null;
    // Someone else may have taken it meanwhile.
    refreshAlerts();
  } finally {
    busyId.value = null;
  }
};

const dialogTarget = (item, target) => ({
  kind: target.kind,
  id: target.alert.id,
  conversationId: item.id,
  question: target.alert.pending_question || '',
  summary: target.kind === 'case' ? target.alert.details : target.alert.summary,
});

const openGuidance = (item, target) =>
  giveBackFlow.value.guide(dialogTarget(item, target));

const giveBack = async (item, target) => {
  busyId.value = `give-back-${item.id}`;
  await giveBackFlow.value.giveBack(dialogTarget(item, target), {
    needsGuidance: false,
  });
  busyId.value = null;
};

// While the AI can go on (backTarget), "Assumir" is confirmed there; the rest
// is confirmed as in the conversation (useAttendanceWindows).
const askedTake = ref(null);
const take = (item, target, backTarget = null) => {
  if (!backTarget) {
    // Taking a case leaves the conversation with whoever has it.
    if (target.kind === 'case') takeNow(item, target);
    else askToTake(chatOf(item), { take: () => takeNow(item, target) });
    return;
  }
  askedTake.value = { item, target };
  giveBackFlow.value.askToTake(dialogTarget(item, backTarget), {
    needsGuidance: backTarget.alert.needs_guidance !== false,
    untilResolved: isWaitingToBeTaken(item, currentAccount.value?.settings),
    takesCase: target.kind === 'case',
  });
};
const takeAsked = () => takeNow(askedTake.value.item, askedTake.value.target);

const acknowledgeBudget = async alert => {
  busyId.value = `budget-${alert.id}`;
  try {
    await CrmAiAgentsAPI.acknowledgeBudgetAlert(alert.id);
    budgetAlerts.value = budgetAlerts.value.filter(
      item => item.id !== alert.id
    );
    store.dispatch('crmAlerts/fetchSummary');
    useAlert(t('CRM_ALERTS.BUDGET.ACKNOWLEDGED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_ATTENDANCE.ERROR')));
    loadBudget();
  } finally {
    busyId.value = null;
  }
};

// "Marcar como feito": the list and the counts come again without it.
const settle = async item => {
  busyId.value = `settle-${item.id}`;
  try {
    await CrmConversationAnalysesAPI.settle(item.id);
    conversations.value = conversations.value.filter(
      other => other.id !== item.id
    );
    useAlert(t('CRM_ATTENDANCE.SETTLED'));
  } catch (error) {
    useAlert(t('CRM_ATTENDANCE.ERROR'));
  } finally {
    busyId.value = null;
    load({ quiet: true });
  }
};

const openTransfer = item => transferDialog.value?.open(item);

const openReminder = item => {
  reminderConversation.value = item;
  nextTick(() => reminderDialog.value?.open());
};

// Com a equipe: one filter at a time, '' for all. A person chip picks (or, when
// it is the one picked, clears) the person.
const selectTeamFilter = (key, value) => {
  teamFilters.value = {
    ...teamFilters.value,
    [key]: value ? String(value) : '',
  };
  replaceQuery({ [key]: value ? String(value) : undefined });
};
const togglePerson = agent =>
  selectTeamFilter(
    'assignee_id',
    teamFilters.value.assignee_id === String(agent.id) ? '' : agent.id
  );
const clearTeamFilters = () => {
  teamFilters.value = teamFiltersOf({});
  replaceQuery(NO_TEAM_QUERY);
};
const teamFilterFields = computed(() => [
  {
    key: 'assignee_id',
    label: t('CRM_ATTENDANCE.FILTERS.ASSIGNEE'),
    all: t('CRM_ATTENDANCE.FILTERS.ALL_PEOPLE'),
    options: teamSummary.value.agents,
  },
  {
    key: 'team_id',
    label: t('CRM_ATTENDANCE.FILTERS.TEAM'),
    all: t('CRM_ATTENDANCE.FILTERS.ALL_TEAMS'),
    options: teamSummary.value.teams,
  },
  {
    key: 'inbox_id',
    label: t('CRM_ATTENDANCE.FILTERS.INBOX'),
    all: t('CRM_ATTENDANCE.FILTERS.ALL_INBOXES'),
    options: teamSummary.value.inboxes,
  },
]);

let searchTimer = null;
const applySearch = () => {
  clearTimeout(searchTimer);
  searchTimer = null;
  const query = searchText.value.trim();
  if (query === searchQuery.value) return;
  searchQuery.value = query;
  replaceQuery({ q: query || undefined });
};
const typeSearch = value => {
  searchText.value = value;
  clearTimeout(searchTimer);
  searchTimer = setTimeout(applySearch, SEARCH_WAIT_MS);
};
const clearSearch = () => {
  searchText.value = '';
  applySearch();
};

const selectType = type => {
  typeFilter.value = type;
  // With the tab: a link with only a type would leave it once the type is off.
  replaceQuery({
    tab: activeTab.value,
    type: type === 'all' ? undefined : type,
  });
};

const clearConversation = () => {
  conversationFilter.value = null;
  replaceQuery({ conversation: undefined });
};

// A link to another view of this page (the bell, a notification) changes the
// address without opening the page again.
watch(
  () => [
    route?.query?.tab,
    route?.query?.type,
    route?.query?.conversation,
    route?.query?.q,
    route?.query?.late,
    ...TEAM_FILTERS.map(key => route?.query?.[key]),
  ],
  ([tab, type, conversation, q]) => {
    // A link to the old Histórico tab while this page is open (the route
    // guard only runs on entry).
    if (tab === 'history') {
      router.replace(historyLocation(route));
      return;
    }
    if (tab === 'late') {
      picksLateTab = true;
      lateLinks.value += 1;
    }
    lateHours.value = lateHoursOf(route?.query);
    askedTab.value = tabOf(route?.query);
    typeFilter.value = type || 'all';
    conversationFilter.value = conversation || null;
    // A search typed and not sent yet stays as it is.
    if (!searchTimer && (q || '') !== searchQuery.value) {
      searchQuery.value = q || '';
      searchText.value = q || '';
    }
    const filters = teamFiltersOf(route?.query);
    if (TEAM_FILTERS.some(key => filters[key] !== teamFilters.value[key]))
      teamFilters.value = filters;
  }
);

// A conversation resolved (by a person, a macro...), opened or snoozed leaves or
// enters the lists. Several at once, such as a bulk action, load only once.
const STATUS_WAIT_MS = 1000;
let statusTimer = null;
const refreshSoon = () => {
  statusTimer ??= setTimeout(() => {
    statusTimer = null;
    refresh();
  }, STATUS_WAIT_MS);
};

let timer = null;
onMounted(() => {
  timer = setInterval(refresh, REFRESH_MS);
  window.addEventListener('focus', refresh);
});
onBeforeUnmount(() => {
  isOpen = false;
  clearInterval(timer);
  clearTimeout(statusTimer);
  clearTimeout(searchTimer);
  window.removeEventListener('focus', refresh);
});

watch(
  [
    activeTab,
    lateHours,
    lateLinks,
    activeType,
    conversationFilter,
    searchQuery,
    teamFilters,
    () => isAdmin.value,
  ],
  () => load(),
  { immediate: true }
);
useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, refreshAlerts);
useEmitter(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, refreshAlerts);
useEmitter(BUS_EVENTS.CRM_AI_BUDGET_ALERT_UPDATED, refreshAlerts);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, refreshAlerts);
useEmitter(BUS_EVENTS.CONVERSATION_STATUS_CHANGED, refreshSoon);
</script>

<template>
  <CrmPageLayout
    :title="t('NEEDS_YOU.TITLE')"
    :description="t('NEEDS_YOU.DESCRIPTION')"
  >
    <template v-if="isDecide" #actions>
      <Button
        size="sm"
        variant="faded"
        color="slate"
        type="button"
        icon="i-lucide-refresh-cw"
        :label="t('NEEDS_YOU.REFRESH')"
        data-testid="needs-you-refresh"
        @click="readDecideAgain"
      />
    </template>

    <!-- The tabs have the line to themselves: they are the page. -->
    <AttendanceTabsScroller v-if="tabs.length > 1" :active-index="activeIndex">
      <TabBar
        :tabs="tabs"
        :initial-active-tab="activeIndex"
        @tab-changed="selectTab"
      />
    </AttendanceTabsScroller>

    <ul
      v-if="budgetAlerts.length"
      data-testid="attendance-budget"
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="alert in budgetAlerts"
        :key="alert.id"
        data-testid="attendance-budget-row"
        class="flex flex-wrap items-start gap-3 px-4 py-3"
      >
        <CrmBudgetAlert
          :alert="alert"
          :is-busy="busyId === `budget-${alert.id}`"
          :disabled="busyId !== null"
          @acknowledge="acknowledgeBudget(alert)"
        />
      </li>
    </ul>

    <NeedsYouDecide
      v-if="isDecide"
      :key="decideRound"
      :has-alerts="budgetAlerts.length > 0"
    />
    <template v-else>
      <!-- What narrows them. The search runs over every tab, in the server: the tab
           counts say where the matches are. A link to one conversation shows it
           alone instead. -->
      <div class="flex flex-col min-w-0 gap-1">
        <div
          class="flex flex-wrap items-center max-w-full min-w-0 gap-2"
          data-testid="attendance-toolbar"
        >
          <label
            v-if="!conversationFilter"
            data-testid="attendance-search"
            class="flex items-center w-full sm:w-auto sm:flex-1 max-w-md min-w-0 gap-2 px-3 mb-0 rounded-lg h-9 bg-n-alpha-1 outline outline-1 -outline-offset-1 outline-n-weak focus-within:outline-n-brand"
          >
            <span
              aria-hidden="true"
              class="i-lucide-search size-4 shrink-0 text-n-slate-10"
            />
            <span class="sr-only">{{ t('CRM_ATTENDANCE.SEARCH.LABEL') }}</span>
            <input
              data-testid="attendance-search-input"
              type="search"
              enterkeyhint="search"
              autocomplete="off"
              :value="searchText"
              :placeholder="t('CRM_ATTENDANCE.SEARCH.PLACEHOLDER')"
              class="reset-base flex-1 w-full min-w-0 !h-auto !p-0 !mb-0 text-sm bg-transparent border-0 outline-none text-n-slate-12 placeholder:text-n-slate-10 [&::-webkit-search-cancel-button]:hidden"
              @input="typeSearch($event.target.value)"
              @keydown.enter.prevent="applySearch"
              @keydown.esc="clearSearch"
            />
            <button
              v-if="searchText"
              type="button"
              data-testid="attendance-search-clear"
              :aria-label="t('CRM_ATTENDANCE.SEARCH.CLEAR')"
              :title="t('CRM_ATTENDANCE.SEARCH.CLEAR')"
              class="inline-flex items-center justify-center p-0 rounded size-6 shrink-0 text-n-slate-11 hover:text-n-slate-12 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
              @click="clearSearch"
            >
              <span aria-hidden="true" class="i-lucide-x size-4" />
            </button>
          </label>
          <AttendanceFilterSelect
            v-if="canBeLate"
            data-testid="attendance-late-filter"
            :label="t('CRM_ATTENDANCE.LATE.LABEL')"
            :all-label="t('CRM_ATTENDANCE.LATE.ANY')"
            :value="lateHours ? String(lateHours) : ''"
            :options="lateOptions"
            @change="selectLate"
          />
          <!-- One compact picker instead of a row of buttons: it never wraps
               on a 320px phone, and leaves there the room of the bell beside
               it. The choice stays in the address (?type=). -->
          <label
            v-if="typeOptions.length"
            class="relative inline-flex items-center h-8 max-w-full min-w-0 gap-1 mb-0 text-sm rounded-lg ps-3 bg-n-alpha-2 text-n-slate-11 hover:bg-n-alpha-3 focus-within:outline focus-within:outline-1 focus-within:outline-n-brand"
            :class="{ 'max-sm:max-w-[calc(100%-2.875rem)]': isAdmin }"
          >
            <!-- No room for it beside the longest type on a 320px phone; the
                 select has its own label. -->
            <span class="shrink-0 max-[359px]:hidden">
              {{
                isPending
                  ? t('CRM_PENDING_ANALYSIS.FILTER.LABEL')
                  : t('CRM_ALERTS.FILTER.TYPE')
              }}
            </span>
            <!-- The global select style draws its own arrow and border; this
                 one sits inside the pill, with the chevron icon below. -->
            <select
              data-testid="attendance-type-filter"
              :value="activeType"
              :aria-label="t('CRM_ALERTS.FILTER.LABEL')"
              class="!w-auto min-w-0 !h-8 !p-0 ltr:!pr-8 rtl:!pl-8 !m-0 !border-0 !rounded-lg !bg-transparent !bg-none !shadow-none !outline-none appearance-none text-sm font-medium text-n-slate-12 cursor-pointer"
              @change="selectType($event.target.value)"
            >
              <option
                v-for="option in typeLabels"
                :key="option.type"
                :value="option.type"
              >
                {{ option.label }}
              </option>
            </select>
            <span
              aria-hidden="true"
              class="absolute pointer-events-none i-lucide-chevron-down size-4 end-2.5 text-n-slate-11"
            />
          </label>
          <Button
            v-if="conversationFilter"
            data-testid="attendance-conversation-filter"
            :label="
              t('CRM_ALERTS.FILTER.CONVERSATION', { id: conversationFilter })
            "
            icon="i-lucide-x"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            @click="clearConversation"
          />
          <div v-if="isAdmin" class="ms-auto">
            <CaseReminderSettings icon-on-phone />
          </div>
        </div>
        <p
          v-if="searchQuery && !conversationFilter"
          data-testid="attendance-search-hint"
          class="mb-0 text-xs break-words text-n-slate-11"
        >
          {{ t('CRM_ATTENDANCE.SEARCH.HINT') }}
        </p>
      </div>

      <!-- Com a equipe: who has how many now (a chip filters by that person), and
           the person, team and inbox pickers. -->
      <div
        v-if="isTeam"
        data-testid="attendance-team-filters"
        class="flex flex-col min-w-0 gap-2"
      >
        <div class="flex flex-wrap items-center max-w-full min-w-0 gap-2">
          <AttendanceFilterSelect
            v-for="field in teamFilterFields"
            :key="field.key"
            :data-testid="`attendance-filter-${field.key}`"
            :label="field.label"
            :all-label="field.all"
            :value="teamFilters[field.key]"
            :options="field.options"
            @change="value => selectTeamFilter(field.key, value)"
          />
          <Button
            v-if="hasTeamFilter"
            data-testid="attendance-clear-filters"
            :label="t('CRM_ATTENDANCE.FILTERS.CLEAR')"
            icon="i-lucide-x"
            variant="ghost"
            color="slate"
            size="sm"
            type="button"
            @click="clearTeamFilters"
          />
        </div>
        <div
          v-if="teamSummary.agents.length"
          data-testid="attendance-team-summary"
          class="flex flex-wrap items-center min-w-0 gap-2"
        >
          <span class="text-xs text-n-slate-11">
            {{ t('CRM_ATTENDANCE.SUMMARY.LABEL') }}
          </span>
          <button
            v-for="agent in teamSummary.agents"
            :key="agent.id"
            type="button"
            data-testid="attendance-team-person"
            :aria-pressed="
              teamFilters.assignee_id === String(agent.id) ? 'true' : 'false'
            "
            :title="
              t(
                'CRM_ATTENDANCE.SUMMARY.PERSON',
                {
                  name: agent.name,
                  n: agent.count,
                },
                agent.count
              )
            "
            class="inline-flex items-center max-w-full min-w-0 gap-1.5 py-0.5 ps-0.5 pe-2 text-xs rounded-xl outline outline-1 focus-visible:outline-2 focus-visible:outline-n-brand"
            :class="
              teamFilters.assignee_id === String(agent.id)
                ? 'bg-n-blue-3 text-n-blue-11 outline-n-blue-7'
                : 'bg-n-alpha-2 text-n-slate-12 outline-n-weak hover:bg-n-alpha-3'
            "
            @click="togglePerson(agent)"
          >
            <Avatar
              :src="agent.avatar_url || ''"
              :name="agent.name || ''"
              :size="20"
              rounded-full
              class="shrink-0"
            />
            <span
              data-testid="attendance-team-person-name"
              class="min-w-0 break-words text-start"
            >
              {{ agent.name }}
            </span>
            <span
              data-testid="attendance-team-person-count"
              class="font-medium shrink-0"
            >
              {{ agent.count }}
            </span>
          </button>
        </div>
      </div>
      <div v-if="isLoading" class="flex justify-center py-10">
        <Spinner />
      </div>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 py-10 text-center"
      >
        <p role="alert" class="mb-0 text-sm text-n-ruby-11">
          {{ t('CRM_ATTENDANCE.LOAD_ERROR') }}
        </p>
        <Button
          :label="t('CRM_ATTENDANCE.RETRY')"
          variant="faded"
          size="sm"
          type="button"
          @click="load()"
        />
      </div>
      <CrmEmptyState
        v-else-if="!conversations.length"
        data-testid="attendance-empty"
        :icon="isLate ? 'i-lucide-radar' : 'i-lucide-headset'"
        :title="emptyTitle"
        :hint="emptyHint"
      />
      <div v-else class="flex flex-col gap-3">
        <ul
          v-if="conversations.length"
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <AttendanceCard
            v-for="item in conversations"
            :key="item.id"
            :item="item"
            :tab="activeTab"
            :late="isLate"
            :can-transfer="canTransfer(item)"
            :can-take-over="canTakeOver(item)"
            :may-give-back="mayGiveBack(item)"
            :is-busy="busyId === item.id"
            :is-giving-back="busyId === `give-back-${item.id}`"
            :is-settling="busyId === `settle-${item.id}`"
            :disabled="busyId !== null"
            @take="take"
            @settle="settle"
            @give-back="giveBack"
            @guide="openGuidance"
            @transfer="openTransfer"
            @remind="openReminder"
          />
        </ul>
        <div v-if="hasMore" class="flex justify-center">
          <Button
            data-testid="attendance-load-more"
            :label="t('CRM_ATTENDANCE.LOAD_MORE')"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            :is-loading="isLoadingMore"
            @click="load({ more: true })"
          />
        </div>
      </div>
    </template>
    <CrmTransferDialog
      ref="transferDialog"
      @transferred="load({ quiet: true })"
      @failed="load({ quiet: true })"
    />
    <ReminderDialog
      ref="reminderDialog"
      :conversation-id="reminderConversation?.id || ''"
      :inbox-id="reminderConversation?.inbox_id"
    />
    <GiveBackFlow
      ref="giveBackFlow"
      @done="refreshAlerts"
      @failed="refreshAlerts"
      @take="takeAsked"
    />
  </CrmPageLayout>
</template>
