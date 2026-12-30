<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';

import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import ReportDailyChart from '../../settings/reports/components/sections/ReportDailyChart.vue';
import ReportStatCards from '../../settings/reports/components/sections/ReportStatCards.vue';
import { formatReportDate } from '../../settings/reports/helpers/reportDates';
import { errorText } from '../../instagramComments/errors';

const props = defineProps({
  profileId: { type: Number, required: true },
});

const VIEWS = { views_search: '--blue-9', views_maps: '--teal-9' };
const ACTIONS = {
  calls: '--blue-9',
  directions: '--teal-9',
  website: '--amber-9',
};
// Only some businesses have them.
const RARE = ['messages', 'bookings', 'menu'];

const { t, locale } = useI18n();
const { formatFullNumber } = useNumberFormatter();
const { run, isPending } = useAbortableRequest();

const days = ref(30);
const numbers = ref(null);
const loadError = ref('');

const periods = computed(() => [
  { key: 7, label: t('REPORT_SECTIONS.PERIODS.DAYS_7') },
  { key: 30, label: t('REPORT_SECTIONS.PERIODS.DAYS_30') },
  { key: 90, label: t('REPORT_SECTIONS.PERIODS.DAYS_90') },
]);
const dateText = date =>
  formatReportDate(new Date(`${date}T12:00:00`), locale.value);

/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const labelOf = metric =>
  t(`GOOGLE_BUSINESS.NUMBERS.METRICS.${metric.toUpperCase()}`);
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */
const cards = computed(() => {
  const { totals, previous } = numbers.value;
  return [
    ...Object.keys(VIEWS),
    ...Object.keys(ACTIONS),
    ...RARE.filter(metric => totals[metric] || previous[metric]),
  ].map(metric => ({
    key: metric,
    label: labelOf(metric),
    value: formatFullNumber(totals[metric]),
    hint: t('GOOGLE_BUSINESS.NUMBERS.BEFORE', {
      count: formatFullNumber(previous[metric]),
      days: numbers.value.days,
    }),
  }));
});
const isEmpty = computed(
  () => !Object.values(numbers.value.totals).some(Boolean)
);
const seriesOf = metrics =>
  Object.entries(metrics).map(([id, color]) => ({
    id,
    label: labelOf(id),
    color: `rgb(var(${color}))`,
  }));

const load = async () => {
  loadError.value = '';
  // Old numbers under the new period would read as the ones of it.
  numbers.value = null;
  try {
    const response = await run(signal =>
      GoogleBusinessAPI.getPerformance(props.profileId, {
        days: days.value,
        signal,
      })
    );
    if (response) numbers.value = response.data;
  } catch (error) {
    loadError.value = errorText(error, t('GOOGLE_BUSINESS.NUMBERS.LOAD_ERROR'));
  }
};
watch(days, load, { immediate: true });
</script>

<template>
  <div class="flex flex-col min-w-0 gap-4">
    <TabBar
      class="max-w-full"
      :tabs="periods"
      :initial-active-tab="periods.findIndex(({ key }) => key === days)"
      @tab-changed="days = $event.key"
    />
    <ListingState
      v-if="!numbers"
      :is-loading="isPending"
      :error="loadError"
      @retry="load"
    />
    <template v-else>
      <p
        class="mb-0 text-sm text-n-slate-11"
        data-testid="google-numbers-dates"
      >
        {{
          t('GOOGLE_BUSINESS.NUMBERS.DATES', {
            from: dateText(numbers.from),
            to: dateText(numbers.to),
          })
        }}
      </p>
      <ReportStatCards :cards="cards" columns="sm:grid-cols-3 lg:grid-cols-5" />
      <p v-if="isEmpty" class="mb-0 text-sm text-n-slate-11">
        {{ t('GOOGLE_BUSINESS.NUMBERS.EMPTY') }}
      </p>
      <ReportDailyChart
        :title="t('GOOGLE_BUSINESS.NUMBERS.VIEWS_BY_DAY')"
        :series="seriesOf(VIEWS)"
        :daily="numbers.daily"
      />
      <ReportDailyChart
        :title="t('GOOGLE_BUSINESS.NUMBERS.ACTIONS_BY_DAY')"
        :series="seriesOf(ACTIONS)"
        :daily="numbers.daily"
      />
    </template>
  </div>
</template>
