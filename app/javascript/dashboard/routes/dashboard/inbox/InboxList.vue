<script setup>
import { computed, ref, watch, onMounted, onUnmounted, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useStore, useMapGetter } from 'dashboard/composables/store';
import { useAlert, useTrack } from 'dashboard/composables';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { usePendingRule } from 'dashboard/composables/usePendingRule';
import wootConstants from 'dashboard/constants/globals';
import { teamStatusesOf } from 'dashboard/helper/pendingRule';
import { INBOX_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';
import { CMD_SNOOZE_NOTIFICATION } from 'dashboard/helper/commandbar/events';
import { findSnoozeTime } from 'dashboard/helper/snoozeHelpers';
import { emitter } from 'shared/helpers/mitt';
import { getUnixTime } from 'date-fns';
import { useCommandBar } from '@chatwoot/jumpbar';
import {
  DEFAULT_INBOX_TAB,
  isInboxTab,
  buildInboxQuery,
  matchesInboxView,
  groupByDay,
  listKeyAction,
} from './helpers/inboxFilters';
import { notificationTarget } from './helpers/notificationTarget';
import {
  activeTileOf,
  shouldShowFilterChips,
  summaryTiles,
} from './helpers/inboxSummary';

import InboxCard from 'dashboard/components-next/Inbox/InboxCard.vue';
import InboxListHeader from './components/InboxListHeader.vue';
import InboxBulkBar from './components/InboxBulkBar.vue';
import InboxWebmailLink from './components/InboxWebmailLink.vue';
import InboxSummaryPanel from './components/InboxSummaryPanel.vue';
import InboxWelcome from './components/InboxWelcome.vue';
import InboxBackgroundWork from './components/InboxBackgroundWork.vue';
import { WEBMAIL_ROUTES } from 'dashboard/routes/dashboard/webmail/helpers/folders';
import IntersectionObserver from 'dashboard/components/IntersectionObserver.vue';
import CmdBarConversationSnooze from 'dashboard/routes/dashboard/commands/CmdBarConversationSnooze.vue';
import CustomSnoozeModal from 'dashboard/components/CustomSnoozeModal.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { uiSettings, updateUISettings } = useUISettings();
const { accountSettings } = usePendingRule();

const notificationList = ref(null);
const page = ref(1);
const status = ref('');
const sortOrder = ref(wootConstants.INBOX_SORT_BY.NEWEST);
const tab = ref(DEFAULT_INBOX_TAB);
const inboxId = ref(null);
const reasons = ref([]);
const isInboxContextMenuOpen = ref(false);
const focusedId = ref(null);
const BULK_LIMIT = 100;
const selectedIds = ref([]);
const selectionMode = ref(false);
const showCustomSnoozeModal = ref(false);

const infiniteLoaderOptions = computed(() => ({
  root: notificationList.value,
  rootMargin: '100px 0px 100px 0px',
}));

const meta = useMapGetter('notifications/getMeta');
const uiFlags = useMapGetter('notifications/getUIFlags');
const records = useMapGetter('notifications/getFilteredNotificationsV4');
const inboxById = useMapGetter('inboxes/getInboxById');
const allInboxes = useMapGetter('inboxes/getInboxes');
const accountLabels = useMapGetter('labels/getLabels');
const currentUserId = useMapGetter('getCurrentUserID');
const webmailAccounts = useMapGetter('webmail/getAccounts');
const webmailUnread = useMapGetter('webmail/getTotalUnread');

// The "E-mails" tab points to the full mailbox (Webmail keeps its route); with
// an email inbox filter, Webmail opens on that account.
const showWebmailLink = computed(
  () => tab.value === 'emails' && (webmailAccounts.value || []).length > 0
);
const webmailRoute = computed(() => {
  const accountIds = (webmailAccounts.value || []).map(account => account.id);
  const query = accountIds.includes(Number(inboxId.value))
    ? { inbox_id: String(inboxId.value) }
    : {};
  return {
    name: WEBMAIL_ROUTES.DASHBOARD,
    params: { accountId: route.params.accountId },
    query,
  };
});

// The Menções tab is a reason itself: the other reasons stay saved for the
// other tabs, but do not filter here (it would hide every mention).
const showReasons = computed(() => tab.value !== 'mentions');
const activeReasons = computed(() => (showReasons.value ? reasons.value : []));

const view = computed(() => ({
  tab: tab.value,
  inboxId: inboxId.value,
  reasons: activeReasons.value,
}));

const inboxFilters = computed(() => ({
  ...buildInboxQuery({
    ...view.value,
    status: status.value,
    sortOrder: sortOrder.value,
    page: page.value,
  }),
}));

const inboxes = computed(() =>
  [...(allInboxes.value || [])].sort((a, b) => a.name.localeCompare(b.name))
);

// Server pages already match the view; this keeps real-time arrivals of
// other tabs and filters out of the list.
const notifications = computed(() =>
  records
    .value(inboxFilters.value)
    .filter(item =>
      matchesInboxView(
        item,
        view.value,
        currentUserId.value,
        teamStatusesOf(accountSettings.value)
      )
    )
);

const groups = computed(() =>
  groupByDay(notifications.value).map(group => ({
    ...group,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`INBOX.GROUPS.${group.key.toUpperCase()}`),
  }))
);
const orderedNotifications = computed(() =>
  groups.value.flatMap(group => group.items)
);

const hasFilters = computed(
  () => !!inboxId.value || activeReasons.value.length > 0
);

const isSummaryCollapsed = computed(
  () => uiSettings.value.inbox_summary_collapsed === true
);

// Same number as the Webmail item of the sidebar; null without email accounts.
const webmailUnreadCount = computed(() =>
  (webmailAccounts.value || []).length ? webmailUnread.value || 0 : null
);

const activeTile = computed(() =>
  activeTileOf(
    view.value,
    summaryTiles({ webmailUnread: webmailUnreadCount.value })
  )
);

// The marked card lives inside the scrolling list. When it scrolls out (or
// mostly out) of sight, the filter shows as chips above the list, which do
// not scroll. Until the first measure, the card counts as visible.
// window.IntersectionObserver: the imported component shadows the global.
const activeTileVisible = ref(true);
let tileObserver = null;

const stopWatchingTile = () => {
  tileObserver?.disconnect();
  tileObserver = null;
};

const watchActiveTile = () => {
  stopWatchingTile();
  activeTileVisible.value = true;
  const Observer = window.IntersectionObserver;
  if (!Observer || isSummaryCollapsed.value || !activeTile.value) return;
  nextTick(() => {
    const card = notificationList.value?.querySelector(
      `[data-summary-tile="${activeTile.value?.key}"]`
    );
    if (!card || tileObserver) return;
    tileObserver = new Observer(
      ([entry]) => {
        activeTileVisible.value =
          entry.isIntersecting && entry.intersectionRatio >= 0.5;
      },
      { root: notificationList.value, threshold: [0, 0.5, 1] }
    );
    tileObserver.observe(card);
  });
};

watch(() => [isSummaryCollapsed.value, activeTile.value?.key], watchActiveTile);

// The cards of the Resumo are the only filter row (no tabs). A filter always
// shows: by the marked card while it is on screen, else as chips.
const activeFilterChips = computed(() => {
  if (
    !shouldShowFilterChips({
      collapsed: isSummaryCollapsed.value,
      activeTile: activeTile.value,
      activeTileVisible: activeTileVisible.value,
    })
  )
    return [];
  const chips = [];
  if (tab.value !== DEFAULT_INBOX_TAB) {
    chips.push({
      key: 'tab',
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      label: t(`INBOX.TABS.${tab.value.toUpperCase()}`),
    });
  }
  if (inboxId.value) {
    chips.push({
      key: 'inbox',
      label: inboxById.value(inboxId.value)?.name || '',
    });
  }
  activeReasons.value.forEach(reason => {
    chips.push({
      key: reason,
      // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
      label: t(`INBOX.FILTERS.REASONS.${reason.toUpperCase()}`),
    });
  });
  return chips;
});

const showEndOfList = computed(() => {
  return uiFlags.value.isAllNotificationsLoaded && !uiFlags.value.isFetching;
});

const showEmptyState = computed(() => {
  return !uiFlags.value.isFetching && !notifications.value.length;
});

const emptyState = computed(() => {
  if (hasFilters.value) {
    return {
      icon: 'i-lucide-list-filter',
      title: t('INBOX.EMPTY.FILTERED.TITLE'),
      description: t('INBOX.EMPTY.FILTERED.DESCRIPTION'),
    };
  }
  const key = tab.value.toUpperCase();
  return {
    icon: tab.value === 'unread' ? 'i-lucide-check-check' : 'i-lucide-inbox',
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    title: t(`INBOX.EMPTY.${key}.TITLE`),
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    description: t(`INBOX.EMPTY.${key}.DESCRIPTION`),
  };
});

const stateInbox = id => inboxById.value(id);

const isSelecting = computed(
  () => selectionMode.value || selectedIds.value.length > 0
);
const isSelected = id => selectedIds.value.includes(id);

const clearSelection = () => {
  selectedIds.value = [];
  selectionMode.value = false;
};

const toggleSelect = item => {
  if (isSelected(item.id)) {
    selectedIds.value = selectedIds.value.filter(id => id !== item.id);
    return;
  }
  if (selectedIds.value.length >= BULK_LIMIT) {
    useAlert(t('INBOX.BULK.LIMIT'));
    return;
  }
  selectedIds.value = [...selectedIds.value, item.id];
};

const selectAll = () => {
  selectionMode.value = true;
  selectedIds.value = orderedNotifications.value
    .slice(0, BULK_LIMIT)
    .map(item => item.id);
};

const toggleSelectionMode = () => {
  if (isSelecting.value) clearSelection();
  else selectionMode.value = true;
};

const BULK_ALERTS = {
  read: 'INBOX.ALERTS.BULK_READ',
  unread: 'INBOX.ALERTS.BULK_UNREAD',
  delete: 'INBOX.ALERTS.BULK_DELETE',
};

const runBulkAction = async action => {
  const ids = [...selectedIds.value];
  if (!ids.length) return;
  try {
    const done = await store.dispatch('notifications/bulkUpdate', {
      ids,
      action,
    });
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    useAlert(t(BULK_ALERTS[action], { count: done.length }));
    clearSelection();
  } catch {
    useAlert(t('INBOX.ALERTS.BULK_ERROR'));
  }
};

const fetchNotifications = () => {
  page.value = 1;
  focusedId.value = null;
  clearSelection();
  store.dispatch('notifications/clear');
  store.dispatch('notifications/index', inboxFilters.value);
};

const loadMoreNotifications = () => {
  if (uiFlags.value.isAllNotificationsLoaded) return;

  page.value += 1;
  store.dispatch('notifications/index', inboxFilters.value);
};

const markNotificationAsRead = async notificationItem => {
  useTrack(INBOX_EVENTS.MARK_NOTIFICATION_AS_READ);

  const { id, primaryActorId, primaryActorType } = notificationItem;
  try {
    await store.dispatch('notifications/read', {
      id,
      primaryActorId,
      primaryActorType,
      unreadCount: meta.value.unreadCount,
    });

    useAlert(t('INBOX.ALERTS.MARK_AS_READ'));
    store.dispatch('notifications/unReadCount');
  } catch {
    // error
  }
};

const markNotificationAsUnRead = async notificationItem => {
  useTrack(INBOX_EVENTS.MARK_NOTIFICATION_AS_UNREAD);

  const { id } = notificationItem;

  try {
    await store.dispatch('notifications/unread', { id });
    useAlert(t('INBOX.ALERTS.MARK_AS_UNREAD'));
    store.dispatch('notifications/unReadCount');
  } catch {
    // error
  }
};

const deleteNotification = async notificationItem => {
  useTrack(INBOX_EVENTS.DELETE_NOTIFICATION);

  try {
    await store.dispatch('notifications/delete', {
      notification: notificationItem,
      unread_count: meta.value.unreadCount,
      count: meta.value.count,
    });

    useAlert(t('INBOX.ALERTS.DELETE'));
  } catch {
    // error
  }
};

const saveView = () => {
  const { inbox_filter_by: filterBy = {} } = uiSettings.value;
  updateUISettings({ inbox_filter_by: { ...filterBy, tab: tab.value } });
};

const setInboxFilter = id => {
  inboxId.value = id;
  fetchNotifications();
};

const setTabFilter = key => {
  tab.value = key;
  saveView();
  fetchNotifications();
};

const setReasonsFilter = list => {
  reasons.value = list;
  fetchNotifications();
};

// A card of the panel opens the list with the filter it counted.
const applySummaryView = summaryView => {
  tab.value = summaryView.tab;
  reasons.value = [...summaryView.reasons];
  inboxId.value = null;
  saveView();
  fetchNotifications();
  notificationList.value?.scrollTo?.({ top: 0 });
};

const toggleSummary = () => {
  updateUISettings({ inbox_summary_collapsed: !isSummaryCollapsed.value });
};

const clearFilters = () => {
  inboxId.value = null;
  reasons.value = [];
  if (tab.value !== DEFAULT_INBOX_TAB) {
    tab.value = DEFAULT_INBOX_TAB;
    saveView();
  }
  fetchNotifications();
};

const removeFilterChip = key => {
  if (key === 'tab') {
    tab.value = DEFAULT_INBOX_TAB;
    saveView();
    fetchNotifications();
    return;
  }
  if (key === 'inbox') {
    setInboxFilter(null);
    return;
  }
  setReasonsFilter(reasons.value.filter(reason => reason !== key));
};

const onFilterChange = option => {
  const { STATUS, SORT_ORDER } = wootConstants.INBOX_FILTER_TYPE;
  if (option.type === STATUS) {
    status.value = option.selected ? option.key : '';
  }
  if (option.type === SORT_ORDER) {
    sortOrder.value = option.key;
  }
  fetchNotifications();
};

const setSavedFilter = () => {
  const { inbox_filter_by: filterBy = {} } = uiSettings.value;
  const { status: savedStatus, tab: savedTab, sort_by: sortBy } = filterBy;
  status.value = savedStatus || '';
  tab.value = isInboxTab(savedTab) ? savedTab : DEFAULT_INBOX_TAB;
  sortOrder.value = sortBy || wootConstants.INBOX_SORT_BY.NEWEST;
  store.dispatch('notifications/setNotificationFilters', inboxFilters.value);
};

// The Caixa de Entrada only sorts notices: an item opens where the reply
// happens (conversation screen, Webmail, or the note of a mention).
const openConversation = async notificationItem => {
  const { id, primaryActorId, primaryActorType, notificationType } =
    notificationItem;
  const target = notificationTarget(notificationItem, route.params.accountId);
  focusedId.value = id;
  if (!target) return;

  useTrack(INBOX_EVENTS.OPEN_CONVERSATION_VIA_INBOX, {
    notificationType,
  });

  try {
    await store.dispatch('notifications/read', {
      id,
      primaryActorId,
      primaryActorType,
      unreadCount: meta.value.unreadCount,
    });
    // to update the unread count in the store realtime
    store.dispatch('notifications/unReadCount');
  } catch {
    // Opening the item matters more than marking it as read.
  }
  router.push(target);
};

// "Adiar" on a card (button, menu or swipe) or on the focused card (Ctrl+K)
// picks the time in the command bar, like the old notification header.
const focusedNotification = () =>
  orderedNotifications.value.find(item => item.id === focusedId.value);

const openSnoozeMenu = notificationItem => {
  focusedId.value = notificationItem.id;
  useCommandBar().open({ page: 'snooze_notification' });
};

const snoozeNotification = async snoozedUntil => {
  const target = focusedNotification();
  if (!target) return;
  try {
    await store.dispatch('notifications/snooze', {
      id: target.id,
      snoozedUntil,
    });
    useAlert(t('INBOX.ALERTS.SNOOZE'));
  } catch {
    // Silently fail without any change in the UI
  }
};

const onCmdSnoozeNotification = snoozeType => {
  if (snoozeType === wootConstants.SNOOZE_OPTIONS.UNTIL_CUSTOM_TIME) {
    showCustomSnoozeModal.value = true;
  } else if (typeof snoozeType === 'number') {
    snoozeNotification(snoozeType);
  } else {
    snoozeNotification(findSnoozeTime(snoozeType) || null);
  }
};

const hideCustomSnoozeModal = () => {
  showCustomSnoozeModal.value = false;
};

const scheduleCustomSnooze = customSnoozeTime => {
  showCustomSnoozeModal.value = false;
  if (customSnoozeTime) {
    snoozeNotification(getUnixTime(customSnoozeTime) || null);
  }
};

// Keyboard: ↑/↓ or j/k move, Enter opens, u toggles read, Delete removes.
const focusedIndex = computed(() =>
  orderedNotifications.value.findIndex(item => item.id === focusedId.value)
);

const moveFocus = step => {
  const list = orderedNotifications.value;
  if (!list.length) return;
  const index = focusedIndex.value;
  const next =
    index === -1 ? 0 : Math.min(Math.max(index + step, 0), list.length - 1);
  focusedId.value = list[next].id;
  nextTick(() => {
    notificationList.value
      ?.querySelector(`[data-notification-id="${focusedId.value}"]`)
      ?.scrollIntoView({ block: 'nearest' });
  });
};

const onListKeydown = event => {
  const action = listKeyAction(event);
  if (!action) return;
  const focused = orderedNotifications.value[focusedIndex.value];
  const actions = {
    next: () => moveFocus(1),
    previous: () => moveFocus(-1),
    open: () =>
      focused && focused.available !== false && openConversation(focused),
    toggle_read: () =>
      focused &&
      (focused.readAt
        ? markNotificationAsUnRead(focused)
        : markNotificationAsRead(focused)),
    snooze: () =>
      focused && focused.available !== false && openSnoozeMenu(focused),
    delete: () => focused && deleteNotification(focused),
    toggle_select: () => focused && toggleSelect(focused),
    clear_selection: () => clearSelection(),
  };
  event.preventDefault();
  actions[action]();
};

watch(
  inboxFilters,
  (newVal, oldVal) => {
    if (newVal !== oldVal) {
      store.dispatch('notifications/updateNotificationFilters', newVal);
    }
  },
  { deep: true }
);

// The browser tab says which page is open ("Visão geral · Chatwoot"); the
// app title comes back when the page closes.
let previousTitle = '';

onMounted(() => {
  previousTitle = document.title;
  document.title = `${t('INBOX.LIST.TITLE')} · ${previousTitle}`;
  emitter.on(CMD_SNOOZE_NOTIFICATION, onCmdSnoozeNotification);
  setSavedFilter();
  fetchNotifications();
  watchActiveTile();
});

onUnmounted(() => {
  document.title = previousTitle;
  emitter.off(CMD_SNOOZE_NOTIFICATION, onCmdSnoozeNotification);
  stopWatchingTile();
});
</script>

<template>
  <section class="flex w-full h-full min-w-0 bg-n-surface-1">
    <div class="flex flex-col w-full h-full min-w-0">
      <InboxListHeader
        :is-context-menu-open="isInboxContextMenuOpen"
        :unread-count="meta.unreadCount || 0"
        :inboxes="inboxes"
        :inbox-id="inboxId"
        :tab="tab"
        :reasons="activeReasons"
        :show-reasons="showReasons"
        :is-selecting="isSelecting"
        @filter="onFilterChange"
        @toggle-selection="toggleSelectionMode"
        @update:inbox-id="setInboxFilter"
        @update:reasons="setReasonsFilter"
        @update:tab="setTabFilter"
        @clear-filters="clearFilters"
      />
      <div
        v-if="activeFilterChips.length"
        class="flex flex-wrap items-center gap-1 px-3 pb-2"
      >
        <span
          v-for="chip in activeFilterChips"
          :key="chip.key"
          class="inline-flex items-center min-w-0 gap-1 py-0.5 ltr:pl-2 ltr:pr-1 rtl:pr-2 rtl:pl-1 text-xs rounded-md bg-n-alpha-2 text-n-slate-12"
          :data-filter-chip="chip.key"
        >
          <span class="break-words">{{ chip.label }}</span>
          <button
            type="button"
            class="flex items-center justify-center flex-shrink-0 p-0 rounded size-4 text-n-slate-11 hover:text-n-slate-12"
            :aria-label="$t('INBOX.FILTERS.REMOVE', { name: chip.label })"
            @click="removeFilterChip(chip.key)"
          >
            <Icon icon="i-lucide-x" class="size-3" />
          </button>
        </span>
        <button
          type="button"
          class="px-1 text-xs font-medium text-n-blue-11 hover:underline"
          @click="clearFilters"
        >
          {{ $t('INBOX.FILTERS.CLEAR') }}
        </button>
      </div>
      <InboxWebmailLink
        v-if="showWebmailLink"
        :to="webmailRoute"
        :unread-count="webmailUnread || 0"
      />
      <InboxBulkBar
        v-if="isSelecting"
        :selected-count="selectedIds.length"
        :visible-count="orderedNotifications.length"
        :is-updating="uiFlags.isUpdating"
        :limit="BULK_LIMIT"
        @select-all="selectAll"
        @clear="clearSelection"
        @action="runBulkAction"
      />
      <div
        ref="notificationList"
        tabindex="0"
        :aria-label="$t('INBOX.LIST.KEYBOARD_HINT')"
        class="flex flex-col flex-1 w-full min-h-0 px-2 pb-4 overflow-x-hidden overflow-y-auto border-t outline-none lg:px-4 border-n-weak"
        @keydown="onListKeydown"
      >
        <InboxWelcome />
        <InboxBackgroundWork />
        <InboxSummaryPanel
          :collapsed="isSummaryCollapsed"
          :view="view"
          :refresh-key="meta.unreadCount || 0"
          :webmail-unread="webmailUnreadCount"
          @select="applySummaryView"
          @toggle="toggleSummary"
        />
        <div
          v-if="groups.length"
          class="items-center hidden gap-3 px-3 pt-3 text-xs font-medium xl:flex text-n-slate-10"
          data-list-columns
        >
          <span class="flex-shrink-0 size-8" />
          <span class="flex-1 min-w-0">{{
            $t('INBOX.LIST.COLUMNS.NOTIFICATION')
          }}</span>
          <span class="flex flex-shrink-0 gap-4">
            <span class="w-40 2xl:w-48">{{
              $t('INBOX.LIST.COLUMNS.INBOX')
            }}</span>
            <span class="w-36 2xl:w-44">{{
              $t('INBOX.LIST.COLUMNS.ASSIGNEE')
            }}</span>
            <span class="w-48 2xl:w-56">{{
              $t('INBOX.LIST.COLUMNS.STATUS')
            }}</span>
            <span class="w-24 text-end">{{
              $t('INBOX.LIST.COLUMNS.TIME')
            }}</span>
          </span>
        </div>
        <section
          v-for="group in groups"
          :key="group.key"
          class="flex flex-col"
          :data-group="group.key"
        >
          <h2
            class="sticky top-0 z-10 px-2 pt-3 pb-1 m-0 text-xs font-medium bg-n-surface-1 text-n-slate-10"
          >
            {{ group.label }}
          </h2>
          <InboxCard
            v-for="notificationItem in group.items"
            :key="notificationItem.id"
            :data-notification-id="notificationItem.id"
            :inbox-item="notificationItem"
            :state-inbox="stateInbox(notificationItem.primaryActor?.inboxId)"
            :account-labels="accountLabels"
            :is-focused="focusedId === notificationItem.id"
            :selection-mode="isSelecting"
            :is-selected="isSelected(notificationItem.id)"
            class="rounded-lg inbox-card hover:bg-n-alpha-1 dark:hover:bg-n-alpha-3"
            @mark-notification-as-read="markNotificationAsRead"
            @mark-notification-as-un-read="markNotificationAsUnRead"
            @delete-notification="deleteNotification"
            @snooze-notification="openSnoozeMenu"
            @toggle-select="toggleSelect"
            @context-menu-open="isInboxContextMenuOpen = true"
            @context-menu-close="isInboxContextMenuOpen = false"
            @click="openConversation(notificationItem)"
          />
        </section>
        <div v-if="uiFlags.isFetching" class="flex justify-center my-4">
          <Spinner class="text-n-brand" />
        </div>
        <div
          v-if="showEmptyState"
          class="flex flex-col items-center gap-2 px-6 py-12 text-center inbox-empty"
        >
          <span
            class="flex items-center justify-center rounded-full size-10 bg-n-alpha-2"
          >
            <Icon :icon="emptyState.icon" class="size-5 text-n-slate-11" />
          </span>
          <p class="mb-0 text-sm font-medium text-n-slate-12">
            {{ emptyState.title }}
          </p>
          <p class="mb-0 text-sm text-n-slate-11">
            {{ emptyState.description }}
          </p>
          <NextButton
            v-if="hasFilters || tab !== DEFAULT_INBOX_TAB"
            :label="$t('INBOX.FILTERS.CLEAR')"
            slate
            sm
            faded
            @click="clearFilters"
          />
        </div>
        <IntersectionObserver
          v-if="!showEndOfList && !uiFlags.isFetching"
          :options="infiniteLoaderOptions"
          @observed="loadMoreNotifications"
        />
      </div>
    </div>
    <CmdBarConversationSnooze />
    <woot-modal
      v-model:show="showCustomSnoozeModal"
      :on-close="hideCustomSnoozeModal"
    >
      <CustomSnoozeModal
        @close="hideCustomSnoozeModal"
        @choose-time="scheduleCustomSnooze"
      />
    </woot-modal>
  </section>
</template>
