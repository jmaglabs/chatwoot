<script setup>
// Two small charts under the numbers of the panel: notifications received
// (last 24 h or 7 days) and how long conversations wait for a reply.
// A bar of the waiting chart opens the list of those conversations.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import BarChart from 'shared/components/charts/BarChart.vue';
import {
  VOLUME_PERIODS,
  WAITING_BUCKET_KEYS,
  WAITING_VIEW,
  buildVolumeChart,
  buildWaitingChart,
  volumeTotal,
} from '../helpers/inboxSummaryCharts';

const props = defineProps({
  summary: { type: Object, default: null },
});

const emit = defineEmits(['select']);

const { t, locale } = useI18n();
const period = ref('last_24h');

const periodOptions = computed(() =>
  VOLUME_PERIODS.map(key => ({
    key,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`INBOX.SUMMARY.CHARTS.PERIODS.${key.toUpperCase()}`),
  }))
);

const volumePoints = computed(
  () => props.summary?.volume?.[period.value] || []
);

const volumeChart = computed(() =>
  buildVolumeChart(volumePoints.value, period.value, {
    label: t('INBOX.SUMMARY.CHARTS.VOLUME_SERIES'),
    locale: locale.value,
  })
);

const volumeCount = computed(() => volumeTotal(volumePoints.value));

const waitingChart = computed(() =>
  buildWaitingChart(props.summary?.waiting?.buckets, {
    label: t('INBOX.SUMMARY.CHARTS.WAITING_SERIES'),
    labels: Object.fromEntries(
      WAITING_BUCKET_KEYS.map(key => [
        key,
        // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
        t(`INBOX.SUMMARY.CHARTS.BUCKETS.${key.toUpperCase()}`),
      ])
    ),
  })
);

// A chart without data is one line: next to a drawn one it would stretch into
// an empty box, so they share a row only when both are alike.
const sideBySide = computed(() => !volumeChart.value === !waitingChart.value);

const openWaiting = () => emit('select', WAITING_VIEW);
</script>

<template>
  <div
    class="grid grid-cols-1 gap-1.5 pt-1.5"
    :class="{ 'md:grid-cols-2': sideBySide }"
  >
    <section
      class="flex flex-col min-w-0 gap-1 px-2.5 py-2 rounded-lg bg-n-solid-2 outline outline-1 outline-n-container"
      data-summary-chart="volume"
    >
      <div class="flex flex-wrap items-center justify-between gap-x-2 gap-y-1">
        <h3 class="m-0 text-xs font-medium break-words text-n-slate-11">
          {{ $t('INBOX.SUMMARY.CHARTS.VOLUME_TITLE') }}
          <span class="font-semibold tabular-nums text-n-slate-12">
            {{ volumeCount }}
          </span>
        </h3>
        <div
          class="flex items-center gap-0.5 p-0.5 rounded-md bg-n-alpha-1"
          role="group"
          :aria-label="$t('INBOX.SUMMARY.CHARTS.PERIOD')"
        >
          <button
            v-for="option in periodOptions"
            :key="option.key"
            type="button"
            :data-summary-period="option.key"
            :aria-pressed="period === option.key"
            class="px-2 py-0.5 text-xs rounded"
            :class="
              period === option.key
                ? 'bg-n-solid-1 text-n-slate-12 font-medium shadow-sm'
                : 'text-n-slate-11 hover:text-n-slate-12'
            "
            @click="period = option.key"
          >
            {{ option.label }}
          </button>
        </div>
      </div>
      <div v-if="volumeChart" class="h-36 min-w-0">
        <BarChart
          :data="volumeChart"
          :aria-label="$t('INBOX.SUMMARY.CHARTS.VOLUME_TITLE')"
          :height="144"
          :max-bar-width="20"
          :bar-gap="2"
          :y-tick-count="2"
          timeseries
          class="[--cw-viz-bar-axis-font-size:11px]"
        />
      </div>
      <p
        v-else
        class="m-0 text-xs break-words text-n-slate-10"
        data-summary-chart-empty
      >
        {{ $t('INBOX.SUMMARY.CHARTS.VOLUME_EMPTY') }}
      </p>
    </section>
    <section
      class="flex flex-col min-w-0 gap-1 px-2.5 py-2 rounded-lg bg-n-solid-2 outline outline-1 outline-n-container"
      data-summary-chart="waiting"
    >
      <div class="flex flex-wrap items-center justify-between gap-x-2 gap-y-1">
        <h3 class="m-0 text-xs font-medium break-words text-n-slate-11">
          {{ $t('INBOX.SUMMARY.CHARTS.WAITING_TITLE') }}
        </h3>
        <button
          v-if="waitingChart"
          type="button"
          class="px-0 py-0 text-xs font-medium text-n-blue-11 hover:underline"
          data-summary-chart-open="waiting"
          @click="openWaiting"
        >
          {{ $t('INBOX.SUMMARY.CHARTS.SEE_LIST') }}
        </button>
      </div>
      <div v-if="waitingChart" class="h-36 min-w-0">
        <BarChart
          :data="waitingChart"
          :aria-label="$t('INBOX.SUMMARY.CHARTS.WAITING_TITLE')"
          :height="144"
          :max-bar-width="40"
          :y-tick-count="2"
          clickable
          class="[--cw-viz-bar-axis-font-size:11px]"
          @item-click="openWaiting"
        />
      </div>
      <p
        v-else
        class="m-0 text-xs break-words text-n-slate-10"
        data-summary-chart-empty
      >
        {{ $t('INBOX.SUMMARY.CHARTS.WAITING_EMPTY') }}
      </p>
    </section>
  </div>
</template>
