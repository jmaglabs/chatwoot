<script setup>
import { ref, unref, provide, computed, watch, onMounted } from 'vue';
import { useStore } from 'vuex';
import { useRouter, useRoute } from 'vue-router';
import {
  useMapGetter,
  useFunctionGetter,
} from 'dashboard/composables/store.js';

import ChatListHeader from './ChatListHeader.vue';
import ConversationList from './ConversationList.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ConversationFilter from 'next/filter/ConversationFilter.vue';
import SaveCustomView from 'next/filter/SaveCustomView.vue';
import ChatTypeTabs from './widgets/ChatTypeTabs.vue';
import DeleteCustomViews from 'dashboard/routes/dashboard/customviews/DeleteCustomViews.vue';
import ConversationBulkActions from './widgets/conversation/conversationBulkActions/Index.vue';
import ConversationApi from 'dashboard/api/inbox/conversation';
import TeleportWithDirection from 'dashboard/components-next/TeleportWithDirection.vue';
import ConversationResolveAttributesModal from 'dashboard/components-next/ConversationWorkflow/ConversationResolveAttributesModal.vue';

import { useUISettings } from 'dashboard/composables/useUISettings';
import { usePendingRule } from 'dashboard/composables/usePendingRule';
import {
  ACTIVE_STATUS_FILTER,
  startingStatus,
  teamStatusFilter,
} from 'dashboard/helper/pendingRule';
import { useAttendanceWindows } from 'dashboard/composables/useAttendanceWindows';
import { useAlert } from 'dashboard/composables';
import { useBulkActions } from 'dashboard/composables/chatlist/useBulkActions';
import { useConversationStatsRefetch } from 'dashboard/composables/chatlist/useConversationStatsRefetch';
import { useFilter } from 'shared/composables/useFilter';
import { useTrack } from 'dashboard/composables';
import { useI18n } from 'vue-i18n';
import {
  useCamelCase,
  useSnakeCase,
} from 'dashboard/composables/useTransformKeys';
import { useEmitter } from 'dashboard/composables/emitter';
import {
  CMD_MARK_UNREAD,
  CMD_SWITCH_TAB,
} from 'dashboard/helper/commandbar/events';
import { useConversationRequiredAttributes } from 'dashboard/composables/useConversationRequiredAttributes';

import { emitter } from 'shared/helpers/mitt';

import wootConstants from 'dashboard/constants/globals';
import { INBOX_TYPES } from 'dashboard/helper/inbox';
import advancedFilterOptions from './widgets/conversation/advancedFilterItems';
import filterQueryGenerator from '../helper/filterQueryGenerator.js';
import { parseRouteFilters } from 'dashboard/helper/validations';
import languages from 'dashboard/components/widgets/conversation/advancedFilterItems/languages';
import countries from 'shared/constants/countries';
import { generateValuesForEditCustomViews } from 'dashboard/helper/customViewsHelper';
import { useConversationRoutePath } from 'dashboard/composables/useConversationRoutePath';
import { useFunctionKeys } from 'dashboard/composables/useFunctionKeys';
import { nextUnreadConversationId } from 'dashboard/helper/functionKeys';
import { isAnsweredBy } from 'dashboard/helper/replyRule';
import {
  getUserPermissions,
  filterItemsByPermission,
} from 'dashboard/helper/permissionsHelper.js';
import { createFiltersMatcher } from '../store/modules/conversations/helpers/filterHelpers';
import {
  isLastMessageSort,
  sortComparator,
} from '../store/modules/conversations/helpers';
import { CONVERSATION_EVENTS } from '../helper/AnalyticsHelper/events';
import { ASSIGNEE_TYPE_TAB_PERMISSIONS } from 'dashboard/constants/permissions.js';

const props = defineProps({
  conversationInbox: { type: [String, Number], default: 0 },
  teamId: { type: [String, Number], default: 0 },
  label: { type: String, default: '' },
  conversationType: { type: String, default: '' },
  foldersId: { type: [String, Number], default: 0 },
  showConversationList: { default: true, type: Boolean },
  isOnExpandedLayout: { default: false, type: Boolean },
});

const emit = defineEmits(['conversationLoad']);
const { uiSettings } = useUISettings();
const { accountSettings } = usePendingRule();
const { t, te } = useI18n();
const router = useRouter();
const route = useRoute();
const store = useStore();
const { buildConversationPath, buildConversationListPath } =
  useConversationRoutePath();

const resolveAttributesModalRef = ref(null);

const activeAssigneeTab = ref(wootConstants.ASSIGNEE_TYPE.ME);
const unreadOnly = ref(false);
const activeStatus = ref(wootConstants.STATUS_TYPE.OPEN);
const sortOptions = useMapGetter('getConversationSortOptions');
const accountUIFlags = useMapGetter('accounts/getUIFlags');
const activeSortBy = ref(wootConstants.SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC);
const showAdvancedFilters = ref(false);
// chatsOnView is to store the chats that are currently visible on the screen,
// which mirrors the conversationList.
const chatsOnView = ref([]);
const foldersQuery = useMapGetter('getAppliedConversationFiltersQuery');
const showAddFoldersModal = ref(false);
const showDeleteFoldersModal = ref(false);
const appliedFilter = ref([]);
const advancedFilterTypes = ref(
  advancedFilterOptions.map(filter => ({
    ...filter,
    attributeName: t(`FILTER.ATTRIBUTES.${filter.attributeI18nKey}`),
  }))
);

const currentUser = useMapGetter('getCurrentUser');
const chatLists = useMapGetter('getFilteredConversations');
const mineChatsList = useMapGetter('getMineChats');
const allChatList = useMapGetter('getAllStatusChats');
const unAssignedChatsList = useMapGetter('getUnAssignedChats');
const participatingChatsList = useMapGetter('getParticipatingChats');
const chatListLoading = useMapGetter('getChatListLoadingStatus');
const activeInbox = useMapGetter('getSelectedInbox');
const conversationStats = useMapGetter('conversationStats/getStats');
const appliedFilters = useMapGetter('getAppliedConversationFiltersV2');
const appliedContactFilter = useMapGetter('getAppliedContactFilter');
const folders = useMapGetter('customViews/getConversationCustomViews');
const agentList = useMapGetter('agents/getAgents');
const teamsList = useMapGetter('teams/getTeams');
const inboxesList = useMapGetter('inboxes/getInboxes');
const campaigns = useMapGetter('campaigns/getAllCampaigns');
const labels = useMapGetter('labels/getConversationLabels');
const currentAccountId = useMapGetter('getCurrentAccountId');
// We can't useFunctionGetter here since it needs to be called on setup?
const getTeamFn = useMapGetter('teams/getTeam');
const getConversationById = useMapGetter('getConversationById');

const {
  selectedConversations,
  selectedInboxes,
  selectConversation,
  deSelectConversation,
  selectAllConversations,
  selectWholeList,
  resetBulkActions,
  isConversationSelected,
  onAssignAgent,
  onAssignLabels,
  onRemoveLabels,
} = useBulkActions();

const { passToAgent, passToTeam, refusesStatus } = useAttendanceWindows();

const {
  initializeStatusAndAssigneeFilterToModal,
  initializeInboxTeamAndLabelFilterToModal,
} = useFilter({
  filteri18nKey: 'FILTER',
  attributeModel: 'conversation_attribute',
});

const { checkMissingAttributes } = useConversationRequiredAttributes();

// computed

const hasAppliedFilters = computed(() => {
  return appliedFilters.value.length !== 0;
});

const activeFolder = computed(() => {
  if (props.foldersId) {
    const activeView = folders.value.filter(
      view => view.id === Number(props.foldersId)
    );
    const [firstValue] = activeView;
    return firstValue;
  }
  return undefined;
});

const getContact = useMapGetter('contacts/getContact');
const folderContactId = useMapGetter('customViews/getActiveFolderContactId');

const activeFolderName = computed(() => {
  return activeFolder.value?.name;
});

const hasActiveFolders = computed(() => {
  return Boolean(activeFolder.value && props.foldersId !== 0);
});

const hasAppliedFiltersOrActiveFolders = computed(() => {
  return hasAppliedFilters.value || hasActiveFolders.value;
});

const currentUserDetails = computed(() => {
  const { id, name } = currentUser.value;
  return { id, name };
});

const userPermissions = computed(() => {
  return getUserPermissions(currentUser.value, currentAccountId.value);
});

const assigneeTabItems = computed(() => {
  return filterItemsByPermission(
    ASSIGNEE_TYPE_TAB_PERMISSIONS,
    userPermissions.value,
    item => item.permissions
  ).map(({ key, count: countKey }) => ({
    key,
    name: t(`CHAT_LIST.ASSIGNEE_TYPE_TABS.${key}`),
    count: conversationStats.value[countKey] || 0,
  }));
});

const showAssigneeInConversationCard = computed(() => {
  return (
    hasAppliedFiltersOrActiveFolders.value ||
    activeAssigneeTab.value === wootConstants.ASSIGNEE_TYPE.ALL
  );
});

// With several statuses together, each conversation says its own.
const showStatusInConversationCard = computed(
  () =>
    !hasAppliedFiltersOrActiveFolders.value &&
    [wootConstants.STATUS_TYPE.ALL, ACTIVE_STATUS_FILTER].includes(
      activeStatus.value
    )
);

const currentPageFilterKey = computed(() => {
  return hasAppliedFiltersOrActiveFolders.value
    ? 'appliedFilters'
    : activeAssigneeTab.value;
});

const inbox = useFunctionGetter('inboxes/getInbox', activeInbox);
const currentPage = useFunctionGetter(
  'conversationPage/getCurrentPageFilter',
  activeAssigneeTab
);
const currentFiltersPage = useFunctionGetter(
  'conversationPage/getCurrentPageFilter',
  currentPageFilterKey
);
const hasCurrentPageEndReached = useFunctionGetter(
  'conversationPage/getHasEndReached',
  currentPageFilterKey
);

const conversationCustomAttributes = useFunctionGetter(
  'attributes/getAttributesByModel',
  'conversation_attribute'
);

const activeAssigneeTabCount = computed(() => {
  const count = assigneeTabItems.value.find(
    item => item.key === activeAssigneeTab.value
  ).count;
  return count;
});

const conversationListPagination = computed(() => {
  const conversationsPerPage = 25;
  const hasChatsOnView =
    chatsOnView.value &&
    Array.isArray(chatsOnView.value) &&
    !chatsOnView.value.length;
  const isNoFiltersOrFoldersAndChatListNotEmpty =
    !hasAppliedFiltersOrActiveFolders.value && hasChatsOnView;
  const isUnderPerPage =
    chatsOnView.value.length < conversationsPerPage &&
    activeAssigneeTabCount.value < conversationsPerPage &&
    activeAssigneeTabCount.value > chatsOnView.value.length;

  if (isNoFiltersOrFoldersAndChatListNotEmpty && isUnderPerPage) {
    return 1;
  }

  return currentPage.value + 1;
});

const isWebmail = computed(
  () => props.conversationType === wootConstants.CONVERSATION_TYPE.WEBMAIL
);

// Email conversations belong to the Webmail: every other list (all,
// mentions, participating, unattended, WhatsApp window, groups, inbox, label, team, folders, filters)
// shows only channel conversations. The server applies the same rule.
const listScope = computed(() => ({
  channelScope: isWebmail.value ? 'email' : 'non_email',
  unreadOnly: unreadOnly.value || undefined,
}));

const conversationFilters = computed(() => {
  return {
    inboxId: props.conversationInbox ? props.conversationInbox : undefined,
    assigneeType: activeAssigneeTab.value,
    status: activeStatus.value,
    sortBy: activeSortBy.value,
    page: conversationListPagination.value,
    labels: props.label ? [props.label] : undefined,
    teamId: props.teamId || undefined,
    conversationType: props.conversationType || undefined,
    ...listScope.value,
  };
});

const activeTeam = computed(() => {
  if (props.teamId) {
    return getTeamFn.value(props.teamId);
  }
  return {};
});

const isWhatsappWindow = computed(
  () =>
    props.conversationType === wootConstants.CONVERSATION_TYPE.WHATSAPP_WINDOW
);

const isGroups = computed(
  () => props.conversationType === wootConstants.CONVERSATION_TYPE.GROUPS
);

const isWaiting = computed(
  () => props.conversationType === wootConstants.CONVERSATION_TYPE.WAITING
);

const isUnattended = computed(
  () => props.conversationType === wootConstants.CONVERSATION_TYPE.UNATTENDED
);

// Nobody owns a WhatsApp group, so its list starts with the open ones of everybody, like the window one.
// "Aguardando resposta" too: its card in the Visão geral counts everybody's open conversations.
const startsOnAllOpen = computed(
  () => isWhatsappWindow.value || isGroups.value || isWaiting.value
);

const pageTitle = computed(() => {
  if (isWebmail.value) return t('SIDEBAR.WEBMAIL');
  if (hasAppliedFilters.value) {
    return t('CHAT_LIST.TAB_HEADING');
  }
  if (inbox.value.name) {
    return inbox.value.name;
  }
  if (activeTeam.value.name) {
    return activeTeam.value.name;
  }
  if (props.label) {
    return `#${props.label}`;
  }
  if (props.conversationType === wootConstants.CONVERSATION_TYPE.MENTION) {
    return t('CHAT_LIST.MENTION_HEADING');
  }
  if (
    props.conversationType === wootConstants.CONVERSATION_TYPE.PARTICIPATING
  ) {
    return t('CONVERSATION_PARTICIPANTS.SIDEBAR_MENU_TITLE');
  }
  if (props.conversationType === wootConstants.CONVERSATION_TYPE.UNATTENDED) {
    return t('CHAT_LIST.UNATTENDED_HEADING');
  }
  if (isWhatsappWindow.value) {
    return t('CHAT_LIST.WHATSAPP_WINDOW_HEADING');
  }
  if (isGroups.value) {
    return t('CHAT_LIST.GROUPS_HEADING');
  }
  if (isWaiting.value) {
    return t('CHAT_LIST.WAITING_HEADING');
  }
  if (hasActiveFolders.value) {
    return activeFolder.value.name;
  }
  return t('CHAT_LIST.TAB_HEADING');
});

function filterByAssigneeTab(conversations) {
  if (activeAssigneeTab.value === wootConstants.ASSIGNEE_TYPE.ME) {
    return conversations.filter(c => isAnsweredBy(c, currentUser.value?.id));
  }
  if (activeAssigneeTab.value === wootConstants.ASSIGNEE_TYPE.UNASSIGNED) {
    return conversations.filter(c => !c.meta?.assignee);
  }
  return [...conversations];
}

const conversationList = computed(() => {
  let localConversationList = [];

  if (!hasAppliedFiltersOrActiveFolders.value) {
    const filters = conversationFilters.value;
    if (
      props.conversationType === wootConstants.CONVERSATION_TYPE.PARTICIPATING
    ) {
      localConversationList = filterByAssigneeTab(
        participatingChatsList.value(filters)
      );
    } else if (activeAssigneeTab.value === 'me') {
      localConversationList = [...mineChatsList.value(filters)];
    } else if (activeAssigneeTab.value === 'unassigned') {
      localConversationList = [...unAssignedChatsList.value(filters)];
    } else {
      localConversationList = [...allChatList.value(filters)];
    }
  } else {
    localConversationList = [...chatLists.value];
  }

  const { channelScope, unreadOnly: onlyUnread } = listScope.value;
  localConversationList = localConversationList.filter(conversation => {
    const channel = conversation.meta?.channel;
    // Phone calls live in "Ligações"; one opened there can still be in the store.
    if (channel === INBOX_TYPES.TWILIO_VOICE) return false;
    const email = channel === INBOX_TYPES.EMAIL;
    if (channelScope && email !== (channelScope === 'email')) return false;
    return !onlyUnread || conversation.unread_count > 0;
  });

  if (activeFolder.value) {
    const { payload } = activeFolder.value.query;
    localConversationList = localConversationList.filter(
      createFiltersMatcher(payload)
    );
  }

  if (
    !hasAppliedFiltersOrActiveFolders.value &&
    (activeSortBy.value === wootConstants.SORT_BY_TYPE.UNREAD ||
      isLastMessageSort(activeSortBy.value))
  ) {
    localConversationList.sort((a, b) =>
      sortComparator(a, b, activeSortBy.value)
    );
  }

  return localConversationList;
});

const showEndOfListMessage = computed(() => {
  return !!(
    conversationList.value.length &&
    hasCurrentPageEndReached.value &&
    !chatListLoading.value
  );
});

const selectedIdSet = useMapGetter('bulkActions/getSelectedConversationIdSet');
const wholeListSelection = useMapGetter('bulkActions/getWholeList');

const allConversationsSelected = computed(() => {
  if (wholeListSelection.value) return true;
  return (
    conversationList.value.length > 0 &&
    conversationList.value.length === selectedConversations.value.length &&
    conversationList.value.every(el => selectedIdSet.value.has(el.id))
  );
});

// A conversation arriving live must not undo "all visible selected": the
// selection keeps what the user chose (not the newcomer), and the link to the
// whole list stays. Unchecking any conversation or clearing ends it.
const visibleSelectionKept = ref(false);
watch(allConversationsSelected, selected => {
  if (selected) visibleSelectionKept.value = true;
});
watch(
  () => selectedConversations.value.length,
  (length, previous) => {
    if (length === 0 || length < previous) visibleSelectionKept.value = false;
  }
);
const allVisibleSelected = computed(
  () => allConversationsSelected.value || visibleSelectionKept.value
);

// "Selecionar todas": the list can have more conversations than the loaded pages.
const listTotal = computed(() => {
  if (hasAppliedFiltersOrActiveFolders.value) {
    return conversationStats.value.allCount || 0;
  }
  return (
    assigneeTabItems.value.find(item => item.key === activeAssigneeTab.value)
      ?.count || 0
  );
});

const canSelectWholeList = computed(
  () =>
    !hasCurrentPageEndReached.value ||
    listTotal.value > conversationList.value.length
);

// A filter has no name: one status filter reads as that status ("Resolvidas"); any
// other filter gets an empty name, and the bar says "deste filtro".
const statusFilterName = computed(() => {
  const [filter, ...rest] = appliedFilters.value;
  if (!filter || rest.length || filter.attributeKey !== 'status') return '';
  if (filter.filterOperator !== 'equal_to') return '';
  const values = []
    .concat(filter.values ?? [])
    .map(value => value?.id ?? value);
  const keys = values.map(
    value => `CHAT_LIST.CHAT_STATUS_FILTER_ITEMS.${value}.TEXT`
  );
  if (!keys.length || !keys.every(key => te(key))) return '';
  return keys.map(key => t(key)).join(', ');
});

const listName = computed(() => {
  if (hasActiveFolders.value) return activeFolder.value.name;
  if (hasAppliedFilters.value) return statusFilterName.value;
  const tabName = assigneeTabItems.value.find(
    item => item.key === activeAssigneeTab.value
  )?.name;
  if (!tabName) return pageTitle.value;
  if (pageTitle.value === t('CHAT_LIST.TAB_HEADING')) return tabName;
  return `${pageTitle.value} · ${tabName}`;
});

const isSelectingWholeList = ref(false);

// With every loaded conversation selected, the next page joins the selection,
// so "all visible selected" (and the link to select the whole list) holds while scrolling.
const extendSelectionOnLoad = ref(false);

async function onSelectWholeList() {
  if (isSelectingWholeList.value) return;
  isSelectingWholeList.value = true;
  try {
    let response;
    if (!hasAppliedFiltersOrActiveFolders.value) {
      response = await ConversationApi.selection(conversationFilters.value);
    } else {
      const queryData = hasActiveFolders.value
        ? activeFolder.value.query
        : filterQueryGenerator(useSnakeCase(appliedFilters.value));
      response = await ConversationApi.filterSelection({
        queryData,
        ...listScope.value,
      });
    }
    const {
      ids,
      inbox_ids: inboxIds,
      count,
      truncated,
      limit,
    } = response.data.payload;
    selectWholeList({ ids, inboxIds, count, truncated, limit });
  } catch (error) {
    useAlert(t('BULK_ACTION.SELECT_ALL.FAILED'));
  } finally {
    isSelectingWholeList.value = false;
  }
}

watch(
  () => conversationList.value.length,
  (length, previous) => {
    if (!extendSelectionOnLoad.value || length <= previous) return;
    extendSelectionOnLoad.value = false;
    if (selectedConversations.value.length > 0 && !wholeListSelection.value) {
      selectAllConversations(true, conversationList);
    }
  }
);

// Selected conversations that are not in the loaded list (whole-list selection).
const offScreenSelectedCount = computed(() => {
  const loaded = new Set(conversationList.value.map(item => item.id));
  return selectedConversations.value.filter(id => !loaded.has(id)).length;
});

const uniqueInboxes = computed(() => {
  return [...new Set(selectedInboxes.value)];
});

// ---------------------- Methods -----------------------
function setFiltersFromUISettings() {
  const { conversations_filter_by: filterBy = {} } = uiSettings.value;
  const { status, order_by: orderBy } = filterBy;
  activeStatus.value = startingStatus(status, accountSettings.value, {
    teamOnly: isUnattended.value,
  });
  activeSortBy.value = sortOptions.value.includes(orderBy)
    ? orderBy
    : wootConstants.SORT_BY_TYPE.LAST_ACTIVITY_AT_DESC;
}

// The open conversations and, under "Conversa nova nasce pendente", the ones waiting to be taken.
const teamStatus = computed(() => teamStatusFilter(accountSettings.value));

// The card of the overview counts the open conversations of everybody, so its list starts with the same ones.
let assigneeTabBefore = activeAssigneeTab.value;
function showAllOpenConversations() {
  const { ALL } = wootConstants.ASSIGNEE_TYPE;
  assigneeTabBefore = activeAssigneeTab.value;
  activeStatus.value = teamStatus.value;
  if (assigneeTabItems.value.some(({ key }) => key === ALL)) {
    activeAssigneeTab.value = ALL;
  }
}

// Cards of the Visão geral open this list with ?summary=: "unread" shows every
// unread conversation the person can see, in any status, and "mine" the open
// ones they answer (Minhas), the same conversations the card counted.
const SUMMARY_VIEWS = {
  unread: { status: 'all', tab: 'all', unread: true },
  mine: { tab: 'me', unread: false },
};
function applySummaryView() {
  const { summary, ...query } = route.query;
  const view = SUMMARY_VIEWS[summary];
  if (!view) return false;

  router.replace({ query });
  activeStatus.value = view.status || teamStatus.value;
  unreadOnly.value = view.unread;
  if (assigneeTabItems.value.some(({ key }) => key === view.tab)) {
    activeAssigneeTab.value = view.tab;
  }
  return true;
}

function emitConversationLoaded() {
  emit('conversationLoad');
}

function fetchFilteredConversations(payload) {
  payload = useSnakeCase(payload);
  let page = currentFiltersPage.value + 1;
  store
    .dispatch('fetchFilteredConversations', {
      queryData: filterQueryGenerator(payload),
      page,
      sortBy: activeSortBy.value,
      ...listScope.value,
    })
    .catch(() => useAlert(t('CHAT_LIST.FETCH_ERROR')))
    // emit even on failure so a deep-linked conversation still loads via
    // fetchConversationIfUnavailable
    .finally(emitConversationLoaded);

  showAdvancedFilters.value = false;
}

function fetchSavedFilteredConversations(payload) {
  payload = useSnakeCase(payload);
  let page = currentFiltersPage.value + 1;
  store
    .dispatch('fetchFilteredConversations', {
      queryData: payload,
      page,
      sortBy: activeSortBy.value,
      ...listScope.value,
    })
    .catch(() => useAlert(t('CHAT_LIST.FETCH_ERROR')))
    .finally(emitConversationLoaded);
}

function onApplyFilter(payload) {
  payload = useSnakeCase(payload);
  showAdvancedFilters.value = false;
  store
    .dispatch('applyConversationFilters', {
      filters: payload,
      listScope: listScope.value,
    })
    .catch(() => useAlert(t('CHAT_LIST.FETCH_ERROR')))
    .finally(emitConversationLoaded);
}

function applyRouteFilters() {
  const { filters: serializedFilters, ...query } = route.query;
  if (!serializedFilters) return false;

  router.replace({ query });
  const filters = parseRouteFilters(serializedFilters);
  if (!filters) return false;

  store.dispatch('setConversationFilters', filters);
  onApplyFilter(filters);
  return true;
}

function closeAdvanceFiltersModal() {
  showAdvancedFilters.value = false;
  appliedFilter.value = [];
}

function onUpdateSavedFilter(payload, folderName) {
  const transformedPayload = useSnakeCase(payload);
  const payloadData = {
    ...unref(activeFolder),
    name: unref(folderName),
    query: filterQueryGenerator(transformedPayload),
  };
  store.dispatch('customViews/update', payloadData);
  closeAdvanceFiltersModal();
}

function onClickOpenAddFoldersModal() {
  showAddFoldersModal.value = true;
}

function onCloseAddFoldersModal() {
  showAddFoldersModal.value = false;
}

function onClickOpenDeleteFoldersModal() {
  showDeleteFoldersModal.value = true;
}

function onCloseDeleteFoldersModal() {
  showDeleteFoldersModal.value = false;
}

function setParamsForEditFolderModal() {
  // Here we are setting the params for edit folder modal to show the existing values.

  // For agent, team, inboxes,and campaigns we get only the id's from the query.
  // So we are mapping the id's to the actual values.

  // For labels we get the name of the label from the query.
  // If we delete the label from the label list then we will not be able to show the label name.

  // For custom attributes we get only attribute key.
  // So we are mapping it to find the input type of the attribute to show in the edit folder modal.
  return {
    agents: agentList.value,
    teams: teamsList.value,
    inboxes: inboxesList.value,
    labels: labels.value,
    campaigns: campaigns.value,
    contacts: [getContact.value(folderContactId.value)],
    languages: languages,
    countries: countries,
    priority: [
      { id: 'low', name: t('CONVERSATION.PRIORITY.OPTIONS.LOW') },
      { id: 'medium', name: t('CONVERSATION.PRIORITY.OPTIONS.MEDIUM') },
      { id: 'high', name: t('CONVERSATION.PRIORITY.OPTIONS.HIGH') },
      { id: 'urgent', name: t('CONVERSATION.PRIORITY.OPTIONS.URGENT') },
    ],
    filterTypes: advancedFilterTypes.value,
    allCustomAttributes: conversationCustomAttributes.value,
  };
}

function initializeExistingFilterToModal() {
  const statusFilter = initializeStatusAndAssigneeFilterToModal(
    activeStatus.value,
    currentUserDetails.value,
    activeAssigneeTab.value
  );
  // TODO: Remove the usage of useCamelCase after migrating useFilter to camelcase
  if (statusFilter) {
    appliedFilter.value = [...appliedFilter.value, useCamelCase(statusFilter)];
  }

  // TODO: Remove the usage of useCamelCase after migrating useFilter to camelcase
  const otherFilters = initializeInboxTeamAndLabelFilterToModal(
    props.conversationInbox,
    inbox.value,
    props.teamId,
    activeTeam.value,
    props.label
  ).map(useCamelCase);

  appliedFilter.value = [...appliedFilter.value, ...otherFilters];
}

function initializeFolderToFilterModal(newActiveFolder) {
  // Here we are setting the params for edit folder modal.
  //  To show the existing values. when we click on edit folder button.

  // Here we get the query from the active folder.
  // And we are mapping the query to the actual values.
  // To show in the edit folder modal by the help of generateValuesForEditCustomViews helper.
  const query = unref(newActiveFolder)?.query?.payload;
  if (!Array.isArray(query)) return;

  const newFilters = query.map(filter => {
    const transformed = useCamelCase(filter);
    const values = Array.isArray(transformed.values)
      ? generateValuesForEditCustomViews(
          useSnakeCase(filter),
          setParamsForEditFolderModal()
        )
      : [];

    return {
      attributeKey: transformed.attributeKey,
      timezone: transformed.timezone,
      attributeModel: transformed.attributeModel,
      customAttributeType: transformed.customAttributeType,
      filterOperator: transformed.filterOperator,
      queryOperator: transformed.queryOperator ?? 'and',
      values,
    };
  });

  appliedFilter.value = [...appliedFilter.value, ...newFilters];
}

function initalizeAppliedFiltersToModal() {
  appliedFilter.value = [...appliedFilters.value];
}

function onToggleAdvanceFiltersModal() {
  if (showAdvancedFilters.value === true) {
    closeAdvanceFiltersModal();
    return;
  }

  if (!hasAppliedFilters.value && !hasActiveFolders.value) {
    initializeExistingFilterToModal();
  }
  if (hasActiveFolders.value) {
    initializeFolderToFilterModal(activeFolder.value);
  }
  if (hasAppliedFilters.value) {
    initalizeAppliedFiltersToModal();
  }

  showAdvancedFilters.value = true;
}

function fetchConversations() {
  store.dispatch('updateChatListFilters', conversationFilters.value);
  store.dispatch('fetchAllConversations').then(emitConversationLoaded);
}

function resetAndFetchData() {
  appliedFilter.value = [];
  resetBulkActions();
  store.dispatch('conversationPage/reset');
  store.dispatch('emptyAllConversations');
  store.dispatch('clearConversationFilters');
  if (hasActiveFolders.value) {
    const payload = activeFolder.value.query;
    fetchSavedFilteredConversations(payload);
  }
  if (props.foldersId) {
    return;
  }
  fetchConversations();
}

// F6 opens the next conversation of the list with unread messages.
useFunctionKeys({
  F6: () => {
    const id = nextUnreadConversationId(
      conversationList.value,
      route.params.conversation_id
    );
    if (!id) {
      useAlert(t('KEYBOARD_SHORTCUTS.FUNCTION_KEYS.NO_UNREAD'));
      return;
    }
    if (String(id) === String(route.params.conversation_id)) return;
    router.push(buildConversationPath(id));
  },
});

// Leaving a contact's history lands on its latest conversation; the expanded list has no open thread.
function resetFilters() {
  const latestConversation =
    appliedContactFilter.value &&
    !props.isOnExpandedLayout &&
    chatLists.value[0];
  if (latestConversation) {
    router.push(buildConversationPath(latestConversation.id));
  }
  resetAndFetchData();
}

function toggleUnreadOnly() {
  unreadOnly.value = !unreadOnly.value;
  if (hasAppliedFilters.value && !hasActiveFolders.value) {
    onApplyFilter(appliedFilters.value);
    return;
  }
  resetAndFetchData();
}

function loadMoreConversations() {
  if (hasCurrentPageEndReached.value || chatListLoading.value) {
    return;
  }
  extendSelectionOnLoad.value =
    allVisibleSelected.value && !wholeListSelection.value;

  if (!hasAppliedFiltersOrActiveFolders.value) {
    fetchConversations();
  } else if (hasActiveFolders.value) {
    const payload = activeFolder.value.query;
    fetchSavedFilteredConversations(payload);
  } else if (hasAppliedFilters.value) {
    fetchFilteredConversations(appliedFilters.value);
  }
}

function updateAssigneeTab(selectedTab) {
  if (activeAssigneeTab.value !== selectedTab) {
    resetBulkActions();
    emitter.emit('clearSearchInput');
    activeAssigneeTab.value = selectedTab;
    if (!currentPage.value) {
      fetchConversations();
    } else {
      store.dispatch('invalidateConversationListRequests');
      store.dispatch('updateChatListFilters', conversationFilters.value);
    }
  }
}

function onBasicFilterChange(value, type) {
  if (type === 'status') {
    activeStatus.value = value;
  } else {
    activeSortBy.value = value;
  }

  if (type === 'sort' && hasAppliedFiltersOrActiveFolders.value) {
    resetBulkActions();
    store.dispatch('conversationPage/reset');
    store.dispatch('emptyAllConversations');

    if (hasActiveFolders.value) {
      fetchSavedFilteredConversations(activeFolder.value.query);
    } else {
      fetchFilteredConversations(appliedFilters.value);
    }
    return;
  }

  resetAndFetchData();
}

function openLastSavedItemInFolder() {
  const lastItemOfFolder = folders.value[folders.value.length - 1];
  const lastItemId = lastItemOfFolder.id;
  router.push({
    name: 'folder_conversations',
    params: { id: lastItemId },
  });
}

function openLastItemAfterDeleteInFolder() {
  if (folders.value.length > 0) {
    openLastSavedItemInFolder();
  } else {
    router.push({ name: 'home' });
    fetchConversations();
  }
}

function redirectToConversationList() {
  router.push(buildConversationListPath());
}

async function assignPriority(priority, conversationId = null) {
  store.dispatch('setCurrentChatPriority', {
    priority,
    conversationId,
  });
  store.dispatch('assignPriority', { conversationId, priority }).then(() => {
    useTrack(CONVERSATION_EVENTS.CHANGE_PRIORITY, {
      newValue: priority,
      from: 'Context menu',
    });
    useAlert(
      t('CONVERSATION.PRIORITY.CHANGE_PRIORITY.SUCCESSFUL', {
        priority: t(
          `CONVERSATION.PRIORITY.OPTIONS.${(priority || 'none').toUpperCase()}`
        ),
        conversationId,
      })
    );
  });
}

async function markAsUnread(conversationId) {
  try {
    await store.dispatch('markMessagesUnread', {
      id: conversationId,
    });
    redirectToConversationList();
  } catch (error) {
    // Ignore error
  }
}
async function markAsRead(conversationId) {
  try {
    await store.dispatch('markMessagesRead', {
      id: conversationId,
    });
  } catch (error) {
    // Ignore error
  }
}

// From the menu of one conversation: whoever has it is asked in a window.
function assignFromMenu(agent, conversationIds) {
  passToAgent(getConversationById.value(conversationIds[0]), agent, () =>
    onAssignAgent(agent, conversationIds)
  );
}

function onAssignTeam(team, conversationId = null) {
  return passToTeam(
    getConversationById.value(conversationId) || { id: conversationId },
    team,
    {
      done: t('CONVERSATION.CARD_CONTEXT_MENU.API.TEAM_ASSIGNMENT.SUCCESFUL', {
        team: team.name,
        conversationId,
      }),
      failed: t('CONVERSATION.CARD_CONTEXT_MENU.API.TEAM_ASSIGNMENT.FAILED'),
    }
  );
}

function toggleConversationStatus(
  conversationId,
  status,
  snoozedUntil,
  customAttributes = null
) {
  const payload = {
    conversationId,
    status,
    snoozedUntil,
  };

  if (customAttributes) {
    payload.customAttributes = customAttributes;
  }

  store.dispatch('toggleStatus', payload).then(failure => {
    useAlert(
      failure
        ? failure.error || t('CONVERSATION.CHANGE_STATUS_FAILED')
        : t('CONVERSATION.CHANGE_STATUS')
    );
  });
}

function handleResolveConversation(conversationId, status, snoozedUntil) {
  if (refusesStatus(getConversationById.value(conversationId), status)) return;
  if (status !== wootConstants.STATUS_TYPE.RESOLVED) {
    toggleConversationStatus(conversationId, status, snoozedUntil);
    return;
  }

  // Check for required attributes before resolving
  const conversation = getConversationById.value(conversationId);
  const currentCustomAttributes = conversation?.custom_attributes || {};
  const { hasMissing, missing } = checkMissingAttributes(
    currentCustomAttributes
  );

  if (hasMissing) {
    // Pass conversation context through the modal's API
    const conversationContext = {
      id: conversationId,
      snoozedUntil,
    };
    resolveAttributesModalRef.value?.open(
      missing,
      currentCustomAttributes,
      conversationContext
    );
  } else {
    toggleConversationStatus(conversationId, status, snoozedUntil);
  }
}

function handleResolveWithAttributes({ attributes, context }) {
  if (context) {
    const existingConversation = getConversationById.value(context.id);
    const currentCustomAttributes =
      existingConversation?.custom_attributes || {};
    const mergedAttributes = { ...currentCustomAttributes, ...attributes };

    toggleConversationStatus(
      context.id,
      wootConstants.STATUS_TYPE.RESOLVED,
      context.snoozedUntil,
      mergedAttributes
    );
  }
}

function allSelectedConversationsStatus(status) {
  if (!selectedConversations.value.length) return false;
  return selectedConversations.value.every(item => {
    return getConversationById.value(item)?.status === status;
  });
}

function toggleSelectAll(check) {
  selectAllConversations(check, conversationList);
}

useConversationStatsRefetch({
  filters: conversationFilters,
  isDisabled: hasAppliedFiltersOrActiveFolders,
});
useEmitter(CMD_SWITCH_TAB, updateAssigneeTab);
useEmitter(CMD_MARK_UNREAD, markAsUnread);

function initializeConversationList() {
  store.dispatch('setChatListFilters', conversationFilters.value);
  setFiltersFromUISettings();
  if (startsOnAllOpen.value) showAllOpenConversations();
  applySummaryView();
  store.dispatch('setChatStatusFilter', activeStatus.value);
  store.dispatch('setChatSortFilter', activeSortBy.value);
  if (!applyRouteFilters()) resetAndFetchData();
  if (hasActiveFolders.value) {
    store.dispatch('campaigns/get');
  }
}

onMounted(() => {
  const savedSort = uiSettings.value.conversations_filter_by?.order_by;
  // Restore account-gated sorts and the starting status after the in-flight
  // account request settles.
  const needsAccount = isLastMessageSort(savedSort) || !accountSettings.value;
  if (needsAccount && accountUIFlags.value.isFetchingItem) {
    watch(
      () => accountUIFlags.value.isFetchingItem,
      initializeConversationList,
      { once: true }
    );
    return;
  }
  initializeConversationList();
});

const deleteConversationDialogRef = ref(null);
const selectedConversationId = ref(null);

async function deleteConversation() {
  try {
    await store.dispatch('deleteConversation', selectedConversationId.value);
    redirectToConversationList();
    selectedConversationId.value = null;
    deleteConversationDialogRef.value.close();
    useAlert(t('CONVERSATION.SUCCESS_DELETE_CONVERSATION'));
  } catch (error) {
    useAlert(t('CONVERSATION.FAIL_DELETE_CONVERSATION'));
  }
}

const handleDelete = conversationId => {
  selectedConversationId.value = conversationId;
  deleteConversationDialogRef.value.open();
};

provide('selectConversation', selectConversation);
provide('deSelectConversation', deSelectConversation);
provide('assignAgent', assignFromMenu);
provide('assignTeam', onAssignTeam);
provide('assignLabels', onAssignLabels);
provide('removeLabels', onRemoveLabels);
provide('updateConversationStatus', handleResolveConversation);
provide('markAsUnread', markAsUnread);
provide('markAsRead', markAsRead);
provide('assignPriority', assignPriority);
provide('isConversationSelected', isConversationSelected);
provide('deleteConversation', handleDelete);

// A card of the Visão geral can open this list while it is already on screen.
watch(
  () => route.query.summary,
  summary => {
    if (!summary || !applySummaryView()) return;
    store.dispatch('setChatStatusFilter', activeStatus.value);
    resetAndFetchData();
  }
);

// Before the watchers that fetch. "Não atendidas" has a start of its own, and the statuses
// of a card (open and pending) have no name in the menu, so they stay in the list it opened.
watch(
  () => [
    props.conversationInbox,
    props.teamId,
    props.label,
    props.conversationType,
    props.foldersId,
  ],
  () => {
    if (!isUnattended.value && activeStatus.value !== ACTIVE_STATUS_FILTER) {
      return;
    }
    setFiltersFromUISettings();
    // From one card to another: the next watcher sees no change in startsOnAllOpen.
    if (startsOnAllOpen.value) activeStatus.value = teamStatus.value;
    store.dispatch('setChatStatusFilter', activeStatus.value);
  }
);

// Before the watchers that fetch. Any other list goes back to the tab and the status of the person.
watch(startsOnAllOpen, isOn => {
  setFiltersFromUISettings();
  if (isOn) showAllOpenConversations();
  else activeAssigneeTab.value = assigneeTabBefore;
  store.dispatch('setChatStatusFilter', activeStatus.value);
});

watch(activeTeam, () => resetAndFetchData());

watch(
  computed(() => props.conversationInbox),
  () => resetAndFetchData()
);
watch(
  computed(() => props.label),
  () => resetAndFetchData()
);
watch(
  computed(() => props.conversationType),
  () => resetAndFetchData()
);

watch(activeFolder, (newVal, oldVal) => {
  if (newVal !== oldVal) {
    store.dispatch('customViews/setActiveConversationFolder', newVal || null);
  }
  resetAndFetchData();
});

watch(chatLists, () => {
  chatsOnView.value = conversationList.value;
});

// Filters can be applied from outside the list, so clear the selection here.
watch(appliedFilters, () => resetBulkActions());
</script>

<template>
  <!-- min-w-0: on a 320 px phone the tabs must scroll inside the list, not widen it past the screen. -->
  <div
    class="flex flex-col flex-shrink-0 min-w-0 conversations-list-wrap bg-n-surface-1 relative"
    :class="[
      { hidden: !showConversationList },
      isOnExpandedLayout ? 'basis-full' : 'w-[340px] 2xl:w-[412px]',
    ]"
  >
    <slot />
    <ChatListHeader
      :page-title="pageTitle"
      :contact-filter="appliedContactFilter"
      :has-applied-filters="hasAppliedFilters"
      :has-active-folders="hasActiveFolders"
      :active-status="activeStatus"
      :unread-only="unreadOnly"
      :is-on-expanded-layout="isOnExpandedLayout"
      :conversation-stats="conversationStats"
      :is-list-loading="chatListLoading && !conversationList.length"
      @toggle-unread="toggleUnreadOnly"
      @add-folders="onClickOpenAddFoldersModal"
      @delete-folders="onClickOpenDeleteFoldersModal"
      @filters-modal="onToggleAdvanceFiltersModal"
      @reset-filters="resetFilters"
      @basic-filter-change="onBasicFilterChange"
    />

    <TeleportWithDirection
      v-if="showAddFoldersModal"
      to="#saveFilterTeleportTarget"
    >
      <SaveCustomView
        v-model="appliedFilter"
        :custom-views-query="foldersQuery"
        :open-last-saved-item="openLastSavedItemInFolder"
        @close="onCloseAddFoldersModal"
      />
    </TeleportWithDirection>

    <DeleteCustomViews
      v-if="showDeleteFoldersModal"
      v-model:show="showDeleteFoldersModal"
      :active-custom-view="activeFolder"
      :custom-views-id="foldersId"
      :open-last-item-after-delete="openLastItemAfterDeleteInFolder"
      @close="onCloseDeleteFoldersModal"
    />

    <ChatTypeTabs
      v-if="!hasAppliedFiltersOrActiveFolders"
      :items="assigneeTabItems"
      :active-tab="activeAssigneeTab"
      is-compact
      @chat-tab-change="updateAssigneeTab"
    />
    <p
      v-if="!chatListLoading && !conversationList.length"
      class="flex overflow-auto justify-center items-center p-4"
    >
      {{ $t('CHAT_LIST.LIST.404') }}
    </p>
    <ConversationBulkActions
      :conversations="selectedConversations"
      :all-conversations-selected="allVisibleSelected"
      :selected-inboxes="uniqueInboxes"
      :show-open-action="allSelectedConversationsStatus('open')"
      :show-resolved-action="allSelectedConversationsStatus('resolved')"
      :show-snoozed-action="allSelectedConversationsStatus('snoozed')"
      :visible-count="selectedConversations.length"
      :off-screen-count="offScreenSelectedCount"
      :list-total="listTotal"
      :list-name="listName"
      :can-select-whole-list="canSelectWholeList"
      :is-selecting-whole-list="isSelectingWholeList"
      :class="isOnExpandedLayout && 'sm:!w-[24rem] !w-full'"
      @select-all-conversations="toggleSelectAll"
      @select-whole-list="onSelectWholeList"
    />
    <ConversationList
      :conversation-list="conversationList"
      :is-loading="chatListLoading"
      :show-end-of-list-message="showEndOfListMessage"
      :label="label"
      :team-id="teamId"
      :folders-id="foldersId"
      :conversation-type="conversationType"
      :show-assignee="showAssigneeInConversationCard"
      :show-status="showStatusInConversationCard"
      :is-on-expanded-layout="isOnExpandedLayout"
      :has-bulk-bar="selectedConversations.length > 0"
      @load-more="loadMoreConversations"
    />
    <Dialog
      ref="deleteConversationDialogRef"
      type="alert"
      :title="
        $t('CONVERSATION.DELETE_CONVERSATION.TITLE', {
          conversationId: selectedConversationId,
        })
      "
      :description="$t('CONVERSATION.DELETE_CONVERSATION.DESCRIPTION')"
      :confirm-button-label="$t('CONVERSATION.DELETE_CONVERSATION.CONFIRM')"
      @confirm="deleteConversation"
      @close="selectedConversationId = null"
    />
    <TeleportWithDirection
      v-if="showAdvancedFilters"
      to="#conversationFilterTeleportTarget"
    >
      <ConversationFilter
        v-model="appliedFilter"
        :folder-name="activeFolderName"
        :is-folder-view="hasActiveFolders"
        @apply-filter="onApplyFilter"
        @update-folder="onUpdateSavedFilter"
        @close="closeAdvanceFiltersModal"
      />
    </TeleportWithDirection>
    <ConversationResolveAttributesModal
      ref="resolveAttributesModalRef"
      @submit="handleResolveWithAttributes"
    />
  </div>
</template>
