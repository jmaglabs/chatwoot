<script setup>
import { computed, onMounted, onUnmounted, ref, watch } from 'vue';
import { RouterLink } from 'vue-router';
import { useI18n } from 'vue-i18n';
import NotificationsAPI from 'dashboard/api/notifications';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import {
  formatReportDuration,
  secondsSince,
} from 'dashboard/routes/dashboard/settings/reports/helpers/reportDurations';
import {
  ALL_VIEW,
  isAllView,
  isTileActive,
  summaryTiles,
  tileClickView,
} from '../helpers/inboxSummary';
import InboxSummaryCharts from './InboxSummaryCharts.vue';
import InboxMyPerformance from './InboxMyPerformance.vue';
import InboxMyEvaluations from './InboxMyEvaluations.vue';

// Panel at the top of the Caixa de Entrada: numbers of what needs attention.
// A card only opens the list with its filter, or the page its number comes
// from; nothing is answered here.
// The cards are the only filter row: a click on the marked card goes back to
// "Tudo", and the header says when nothing is filtered.
const props = defineProps({
  collapsed: { type: Boolean, default: false },
  // Current view of the list: { tab, reasons, inboxId }.
  view: { type: Object, default: () => ({}) },
  // Changes when notifications arrive or are read: the panel reloads.
  refreshKey: { type: [Number, String], default: 0 },
  // Unread emails of the Webmail, as in the sidebar. null: no email account.
  webmailUnread: { type: Number, default: null },
});

const emit = defineEmits(['select', 'toggle']);

const { t } = useI18n();
const summary = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
// Bumped by the refresh button only: "Meu desempenho" reloads with it, not
// with every notification.
const reloadKey = ref(0);
let refreshTimer = null;
const REFRESH_DELAY = 1500;

const fetchSummary = async () => {
  isLoading.value = true;
  try {
    const { data } = await NotificationsAPI.getSummary();
    summary.value = data;
    hasError.value = false;
  } catch {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
};

const refreshAll = () => {
  reloadKey.value += 1;
  fetchSummary();
};

const scheduleRefresh = () => {
  clearTimeout(refreshTimer);
  refreshTimer = setTimeout(fetchSummary, REFRESH_DELAY);
};

const tileHint = key => {
  if (key !== 'waiting') {
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return t(`INBOX.SUMMARY.HINTS.${key.toUpperCase()}`);
  }
  const oldest = summary.value?.waiting?.oldest_since;
  if (!oldest) return t('INBOX.SUMMARY.HINTS.WAITING_NONE');
  return t('INBOX.SUMMARY.HINTS.WAITING_OLDEST', {
    time: formatReportDuration(secondsSince(oldest), t),
  });
};

const tileAriaLabel = (tile, active, params) => {
  if (tile.page) return t('INBOX.SUMMARY.OPEN_PAGE', params);
  return active
    ? t('INBOX.SUMMARY.OPEN_ACTIVE', params)
    : t('INBOX.SUMMARY.OPEN', params);
};

const tiles = computed(() =>
  summaryTiles({
    summary: summary.value,
    webmailUnread: props.webmailUnread,
  }).map(tile => {
    const count = tile.count(summary.value);
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    const label = t(`INBOX.SUMMARY.TILES.${tile.key.toUpperCase()}`);
    const shown = typeof count === 'number' ? count : '–';
    const active = isTileActive(tile, props.view);
    const hint = tileHint(tile.hint || tile.key);
    // The hint goes in the spoken name too: "não lidas" tells that the
    // number is only part of the list the card opens.
    const params = { label, count: shown, hint };
    return {
      ...tile,
      label,
      shown,
      hint,
      active,
      highlight: typeof count === 'number' && count > 0,
      ariaLabel: tileAriaLabel(tile, active, params),
      // A card of another page is a link; the others filter the list.
      attrs: tile.page
        ? { to: tile.page }
        : { type: 'button', 'aria-pressed': active },
    };
  })
);

// Columns of a wide screen by number of cards, so no row ends with a hole:
// one row up to 9 cards, two rows of 5 with 10 and of 6 with 11, where the
// last card takes two places.
const WIDE_COLUMNS = {
  7: 'xl:grid-cols-7',
  8: '2xl:grid-cols-8',
  9: 'lg:grid-cols-5 2xl:grid-cols-9',
  10: 'lg:grid-cols-5',
  11: 'lg:grid-cols-6',
};
const gridClass = computed(() => WIDE_COLUMNS[tiles.value.length]);
const lastTileClass = computed(() =>
  tiles.value.length === 11
    ? 'last:col-span-2'
    : 'last:odd:col-span-2 sm:last:odd:col-span-1'
);

const onTileClick = tile => {
  if (!tile.page) emit('select', tileClickView(tile, props.view));
};

const isAll = computed(() => isAllView(props.view));
const hasActiveTile = computed(() => tiles.value.some(tile => tile.active));

watch(
  () => props.refreshKey,
  () => {
    if (!props.collapsed) scheduleRefresh();
  }
);

watch(
  () => props.collapsed,
  collapsed => {
    if (!collapsed) fetchSummary();
  }
);

onMounted(() => {
  if (!props.collapsed) fetchSummary();
});

onUnmounted(() => clearTimeout(refreshTimer));
</script>

<template>
  <section class="flex flex-col px-1 pt-2 pb-1 inbox-summary">
    <div class="flex items-center justify-between min-w-0 gap-2 px-1">
      <div class="flex flex-wrap items-center min-w-0 gap-x-2 gap-y-0.5">
        <h2 class="m-0 text-xs font-medium break-words text-n-slate-10">
          {{ $t('INBOX.SUMMARY.TITLE') }}
        </h2>
        <span
          v-if="isAll"
          class="text-xs break-words text-n-slate-11"
          data-view-all
        >
          {{ $t('INBOX.SUMMARY.SHOWING_ALL') }}
        </span>
        <button
          v-else-if="!collapsed && hasActiveTile"
          type="button"
          class="text-xs font-medium break-words text-n-blue-11 hover:underline"
          data-show-all
          @click="emit('select', ALL_VIEW)"
        >
          {{ $t('INBOX.SUMMARY.SHOW_ALL') }}
        </button>
      </div>
      <div class="flex items-center flex-shrink-0 gap-1">
        <NextButton
          v-if="!collapsed"
          icon="i-lucide-refresh-cw"
          slate
          xs
          ghost
          data-summary-refresh
          :is-loading="isLoading"
          :aria-label="$t('INBOX.SUMMARY.REFRESH')"
          :title="$t('INBOX.SUMMARY.REFRESH')"
          @click="refreshAll"
        />
        <NextButton
          :icon="collapsed ? 'i-lucide-chevron-down' : 'i-lucide-chevron-up'"
          slate
          xs
          ghost
          data-summary-toggle
          :aria-expanded="!collapsed"
          :aria-label="
            collapsed ? $t('INBOX.SUMMARY.SHOW') : $t('INBOX.SUMMARY.HIDE')
          "
          :title="
            collapsed ? $t('INBOX.SUMMARY.SHOW') : $t('INBOX.SUMMARY.HIDE')
          "
          @click="emit('toggle')"
        />
      </div>
    </div>
    <template v-if="!collapsed">
      <div
        v-if="hasError && !summary"
        class="flex flex-wrap items-center gap-2 px-1 py-2 text-xs text-n-slate-11"
        data-summary-error
      >
        <span class="break-words">{{ $t('INBOX.SUMMARY.ERROR') }}</span>
        <button
          type="button"
          class="font-medium text-n-blue-11 hover:underline"
          @click="fetchSummary"
        >
          {{ $t('INBOX.SUMMARY.RETRY') }}
        </button>
      </div>
      <!-- The cards stay even without numbers: they are the filter row. -->
      <div
        class="grid grid-cols-2 gap-1.5 pt-1.5 sm:grid-cols-4"
        :class="gridClass"
      >
        <component
          :is="tile.page ? RouterLink : 'button'"
          v-for="tile in tiles"
          :key="tile.key"
          v-bind="tile.attrs"
          :data-summary-tile="tile.key"
          :aria-label="tile.ariaLabel"
          class="flex flex-col min-w-0 gap-0.5 px-2.5 py-2 transition-colors rounded-lg outline outline-1 text-start focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-n-brand"
          :class="[
            lastTileClass,
            tile.active
              ? 'bg-n-solid-active outline-n-brand shadow-sm'
              : 'bg-n-solid-2 outline-n-container hover:bg-n-alpha-2',
          ]"
          @click="onTileClick(tile)"
        >
          <span
            class="flex items-center min-w-0 gap-1.5 text-xs font-medium text-n-slate-11"
          >
            <Icon
              :icon="tile.icon"
              class="flex-shrink-0 size-3.5"
              :class="tile.color"
            />
            <span class="min-w-0 break-words">{{ tile.label }}</span>
          </span>
          <span
            class="text-lg font-semibold leading-6 tabular-nums"
            :class="tile.highlight ? 'text-n-slate-12' : 'text-n-slate-10'"
          >
            {{ tile.shown }}
          </span>
          <span
            class="text-xs break-words text-n-slate-10"
            :data-summary-hint="tile.key"
          >
            {{ tile.hint }}
          </span>
        </component>
      </div>
      <InboxSummaryCharts
        v-if="summary"
        :summary="summary"
        @select="view => emit('select', view)"
      />
      <InboxMyPerformance :reload-key="reloadKey" />
      <InboxMyEvaluations :reload-key="reloadKey" />
    </template>
  </section>
</template>
