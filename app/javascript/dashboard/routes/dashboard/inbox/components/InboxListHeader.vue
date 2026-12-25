<script setup>
import { ref, computed, watch, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import { useEventListener } from '@vueuse/core';
import { useStore } from 'dashboard/composables/store';
import { useAlert, useTrack } from 'dashboard/composables';
import { INBOX_EVENTS } from 'dashboard/helper/AnalyticsHelper/events';

import NextButton from 'dashboard/components-next/button/Button.vue';
import InboxOptionMenu from './InboxOptionMenu.vue';
import InboxDisplayMenu from './InboxDisplayMenu.vue';
import InboxFilterMenu from './InboxFilterMenu.vue';

const props = defineProps({
  isContextMenuOpen: { type: Boolean, default: false },
  unreadCount: { type: Number, default: 0 },
  inboxes: { type: Array, default: () => [] },
  inboxId: { type: Number, default: null },
  tab: { type: String, default: 'all' },
  reasons: { type: Array, default: () => [] },
  showReasons: { type: Boolean, default: true },
  isSelecting: { type: Boolean, default: false },
});

const emit = defineEmits([
  'redirect',
  'filter',
  'update:inboxId',
  'update:reasons',
  'update:tab',
  'clearFilters',
  'toggleSelection',
]);

const { t } = useI18n();
const store = useStore();

const showInboxDisplayMenu = ref(false);
const showInboxOptionMenu = ref(false);
const showFilterMenu = ref(false);
const filterAnchor = ref(null);
// The filter panel opens toward the inline start of its button. On narrow
// screens (320 px) the header wraps and the button sits near the start edge,
// so the panel would leave the screen. Then it opens toward the end and, if
// it still does not fit, slides back inside the screen.
const filterOpensToEnd = ref(false);
const filterPanelShift = ref(0);
// Same width as the panel: w-72 (288 px), capped at max-w-[calc(100vw-2rem)].
const FILTER_PANEL_WIDTH = 288;
const SCREEN_MARGIN = 8;

const placeFilterPanel = () => {
  filterOpensToEnd.value = false;
  filterPanelShift.value = 0;
  const anchor = filterAnchor.value;
  if (!anchor) return;
  const rect = anchor.getBoundingClientRect();
  const viewport = window.innerWidth;
  const width = Math.min(FILTER_PANEL_WIDTH, viewport - 32);
  const isRtl = window.getComputedStyle(anchor).direction === 'rtl';
  const minLeft = SCREEN_MARGIN;
  const maxLeft = viewport - SCREEN_MARGIN - width;
  const startLeft = isRtl ? rect.left : rect.right - width;
  if (startLeft >= minLeft && startLeft <= maxLeft) return;
  const endLeft = isRtl ? rect.right - width : rect.left;
  const left = Math.min(Math.max(endLeft, minLeft), maxLeft);
  filterOpensToEnd.value = true;
  filterPanelShift.value = Math.round(left - endLeft);
};

const toggleFilterMenu = () => {
  if (!showFilterMenu.value) placeFilterPanel();
  showFilterMenu.value = !showFilterMenu.value;
};

// Turning the phone moves the button while the panel is open.
useEventListener(window, 'resize', async () => {
  if (!showFilterMenu.value) return;
  await nextTick();
  placeFilterPanel();
});

const filterMenuPosition = computed(() =>
  filterOpensToEnd.value ? 'ltr:left-0 rtl:right-0' : 'ltr:right-0 rtl:left-0'
);

const filterMenuStyle = computed(() =>
  filterPanelShift.value
    ? { transform: `translateX(${filterPanelShift.value}px)` }
    : {}
);

const activeFilterCount = computed(
  () =>
    (props.inboxId ? 1 : 0) +
    (props.tab && props.tab !== 'all' ? 1 : 0) +
    props.reasons.length
);

const filterLabel = computed(() =>
  activeFilterCount.value
    ? t('INBOX.FILTERS.BUTTON_COUNT', { count: activeFilterCount.value })
    : t('INBOX.FILTERS.BUTTON')
);

watch(
  () => props.isContextMenuOpen,
  isOpen => {
    if (!isOpen) return;
    showInboxDisplayMenu.value = false;
    showInboxOptionMenu.value = false;
    showFilterMenu.value = false;
  },
  { immediate: true }
);

const markAllRead = () => {
  useTrack(INBOX_EVENTS.MARK_ALL_NOTIFICATIONS_AS_READ);
  store.dispatch('notifications/readAll').then(() => {
    useAlert(t('INBOX.ALERTS.MARK_ALL_READ'));
  });
};

const deleteAll = () => {
  store.dispatch('notifications/deleteAll').then(() => {
    useAlert(t('INBOX.ALERTS.DELETE_ALL'));
  });
};

const deleteAllRead = () => {
  store.dispatch('notifications/deleteAllRead').then(() => {
    useAlert(t('INBOX.ALERTS.DELETE_ALL_READ'));
  });
};

const onInboxOptionMenuClick = key => {
  const actions = {
    mark_all_read: markAllRead,
    delete_all: deleteAll,
    delete_all_read: deleteAllRead,
  };
  actions[key]?.();
  emit('redirect');
};

const onFilterChange = option => {
  emit('filter', option);
  showInboxDisplayMenu.value = false;
  emit('redirect');
};
</script>

<template>
  <div
    class="flex flex-wrap items-center justify-between w-full gap-x-2 gap-y-1 min-h-[3.25rem] py-2 ltr:pl-4 rtl:pr-4 ltr:pr-3 rtl:pl-3"
  >
    <!-- min-w keeps "Entrada" whole at 320 px: the actions wrap instead. -->
    <div
      class="flex flex-wrap items-center flex-1 min-w-[8rem] gap-x-2 gap-y-1"
    >
      <h1 class="min-w-0 text-heading-3 text-n-slate-12">
        {{ $t('INBOX.LIST.TITLE') }}
      </h1>
      <span
        v-if="unreadCount"
        class="flex-shrink-0 px-1.5 py-0.5 text-xs font-medium rounded-md bg-n-brand/10 text-n-blue-11 unread-count"
      >
        {{ $t('INBOX.LIST.UNREAD_COUNT', { count: unreadCount }) }}
      </span>
    </div>
    <div class="relative flex items-center flex-shrink-0 gap-1">
      <NextButton
        v-tooltip.top="$t('INBOX.LIST.SELECT')"
        icon="i-lucide-list-checks"
        slate
        xs
        :variant="isSelecting ? 'faded' : 'ghost'"
        :aria-label="$t('INBOX.LIST.SELECT')"
        :aria-pressed="isSelecting"
        data-test="inbox-select-button"
        @click="emit('toggleSelection')"
      />
      <div ref="filterAnchor" class="relative">
        <NextButton
          :label="filterLabel"
          icon="i-lucide-list-filter"
          slate
          xs
          :variant="showFilterMenu || activeFilterCount ? 'faded' : 'ghost'"
          data-test="inbox-filter-button"
          @click="toggleFilterMenu"
        />
        <InboxFilterMenu
          v-if="showFilterMenu"
          v-on-clickaway="() => (showFilterMenu = false)"
          class="absolute mt-1 top-full"
          :class="filterMenuPosition"
          :style="filterMenuStyle"
          :inboxes="inboxes"
          :inbox-id="inboxId"
          :tab="tab"
          :reasons="reasons"
          :show-reasons="showReasons"
          @update:inbox-id="emit('update:inboxId', $event)"
          @update:reasons="emit('update:reasons', $event)"
          @update:tab="emit('update:tab', $event)"
          @clear="emit('clearFilters')"
        />
      </div>
      <div class="relative">
        <NextButton
          v-tooltip.top="$t('INBOX.LIST.DISPLAY_DROPDOWN')"
          icon="i-lucide-arrow-down-up"
          slate
          xs
          :variant="showInboxDisplayMenu ? 'faded' : 'ghost'"
          :aria-label="$t('INBOX.LIST.DISPLAY_DROPDOWN')"
          @click="showInboxDisplayMenu = !showInboxDisplayMenu"
        />
        <InboxDisplayMenu
          v-if="showInboxDisplayMenu"
          v-on-clickaway="() => (showInboxDisplayMenu = false)"
          class="absolute mt-1 top-full ltr:right-0 rtl:left-0"
          @filter="onFilterChange"
        />
      </div>
      <div class="relative">
        <NextButton
          v-tooltip.top="$t('INBOX.LIST.MORE_ACTIONS')"
          icon="i-lucide-ellipsis-vertical"
          slate
          xs
          :variant="showInboxOptionMenu ? 'faded' : 'ghost'"
          :aria-label="$t('INBOX.LIST.MORE_ACTIONS')"
          @click="showInboxOptionMenu = !showInboxOptionMenu"
        />
        <InboxOptionMenu
          v-if="showInboxOptionMenu"
          v-on-clickaway="() => (showInboxOptionMenu = false)"
          class="absolute mt-1 top-full ltr:right-0 rtl:left-0"
          @option-click="onInboxOptionMenuClick"
        />
      </div>
    </div>
  </div>
</template>
