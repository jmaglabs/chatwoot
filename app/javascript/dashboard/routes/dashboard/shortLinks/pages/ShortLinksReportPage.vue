<script setup>
// "Relatório": the clicks of the short links in a period, of all of them, of
// one link or of one campaign (which comes in the address).
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute } from 'vue-router';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useAccount } from 'dashboard/composables/useAccount';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import ShortLinksAPI from 'dashboard/api/shortLinks';
import {
  EXACT_TEXT,
  linkLabel,
  plainAddress,
} from 'dashboard/helper/shortLinks';

import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CrmPageLayout from '../../crm/components/CrmPageLayout.vue';
import ReportBreakdownList from '../../settings/reports/components/sections/ReportBreakdownList.vue';
import ReportDailyChart from '../../settings/reports/components/sections/ReportDailyChart.vue';
import ReportStatCards from '../../settings/reports/components/sections/ReportStatCards.vue';
import { formatReportDate } from '../../settings/reports/helpers/reportDates';
import { SHORT_LINK_ROUTES } from '../shortLinks.routes';

const DEVICES = ['mobile', 'desktop', 'tablet', 'other'];

const { t, locale } = useI18n();
const route = useRoute();
const { accountScopedRoute } = useAccount();
const { formatFullNumber } = useNumberFormatter();
const { run, isPending } = useAbortableRequest();

const days = ref(30);
const report = ref(null);
const link = ref(null); // the link of the address, when the report is of one
const loadError = ref('');

const one = value => (typeof value === 'string' ? value : '');
const linkId = computed(() => one(route.query.short_link_id));
const campaign = computed(() =>
  linkId.value ? '' : one(route.query.campaign)
);

const periods = computed(() => [
  { key: 7, label: t('REPORT_SECTIONS.PERIODS.DAYS_7') },
  { key: 30, label: t('REPORT_SECTIONS.PERIODS.DAYS_30') },
  { key: 90, label: t('REPORT_SECTIONS.PERIODS.DAYS_90') },
]);

const filterText = computed(() => {
  if (link.value) {
    return t('SHORT_LINKS.REPORT.ONE_LINK', { name: linkLabel(link.value) });
  }
  return campaign.value
    ? t('SHORT_LINKS.REPORT.ONE_CAMPAIGN', { name: campaign.value })
    : '';
});

const dateText = (seconds, format) =>
  formatReportDate(new Date(seconds * 1000), locale.value, format);
const clicksText = count =>
  t('SHORT_LINKS.CLICKS', { count: formatFullNumber(count) }, count);
const clicksMetric = count => [
  {
    key: 'clicks',
    label: t('SHORT_LINKS.REPORT.CLICKS'),
    value: formatFullNumber(count),
  },
];

const cards = computed(() => {
  const { total, days: counted, by_day: byDay } = report.value;
  const best = byDay.reduce(
    (top, day) => (day.clicks > (top?.clicks || 0) ? day : top),
    null
  );
  return [
    {
      key: 'total',
      label: t('SHORT_LINKS.REPORT.CARDS.TOTAL'),
      value: formatFullNumber(total),
    },
    {
      key: 'average',
      label: t('SHORT_LINKS.REPORT.CARDS.AVERAGE'),
      value: formatFullNumber(Math.round((total / counted) * 10) / 10),
    },
    {
      key: 'best',
      label: t('SHORT_LINKS.REPORT.CARDS.BEST_DAY'),
      value: best
        ? formatReportDate(
            new Date(`${best.date}T12:00:00`),
            locale.value,
            'dayMonth'
          )
        : t('SHORT_LINKS.REPORT.CARDS.NONE'),
      hint: best ? clicksText(best.clicks) : '',
    },
  ];
});

const series = computed(() => [
  {
    id: 'clicks',
    label: t('SHORT_LINKS.REPORT.CLICKS'),
    color: 'rgb(var(--blue-9))',
  },
]);

const sources = computed(() =>
  report.value.sources.map(({ host, clicks }) => ({
    key: host || 'direct',
    title: host || t('SHORT_LINKS.REPORT.SOURCES.DIRECT'),
    metrics: clicksMetric(clicks),
  }))
);
const deviceNames = computed(() => ({
  mobile: t('SHORT_LINKS.REPORT.DEVICES.MOBILE'),
  desktop: t('SHORT_LINKS.REPORT.DEVICES.DESKTOP'),
  tablet: t('SHORT_LINKS.REPORT.DEVICES.TABLET'),
  other: t('SHORT_LINKS.REPORT.DEVICES.OTHER'),
}));
const devices = computed(() =>
  report.value.devices
    .filter(({ device, clicks }) => clicks && DEVICES.includes(device))
    .sort((a, b) => b.clicks - a.clicks)
    .map(({ device, clicks }) => ({
      key: device,
      title: deviceNames.value[device],
      metrics: clicksMetric(clicks),
    }))
);
const topLinks = computed(() =>
  report.value.links.map(found => ({
    key: found.id,
    title: linkLabel(found),
    subtitle: plainAddress(found.short_url),
    metrics: clicksMetric(found.clicks),
  }))
);
const topCampaigns = computed(() =>
  report.value.campaigns.map(({ name, clicks }) => ({
    key: name,
    title: name,
    metrics: clicksMetric(clicks),
  }))
);

const load = async () => {
  loadError.value = '';
  // Old numbers under the new period would read as the ones of it.
  report.value = null;
  link.value = null;
  try {
    const responses = await run(signal =>
      Promise.all([
        ShortLinksAPI.report({
          days: days.value,
          timezone: Intl.DateTimeFormat().resolvedOptions().timeZone,
          short_link_id: linkId.value || undefined,
          campaign: campaign.value || undefined,
          signal,
        }),
        linkId.value ? ShortLinksAPI.show(linkId.value) : null,
      ])
    );
    if (!responses) return;
    const [{ data }, found] = responses;
    link.value = found ? found.data.payload : null;
    report.value = data.payload;
  } catch {
    loadError.value = t('SHORT_LINKS.REPORT.LOAD_ERROR');
  }
};

watch(
  () => [
    route.name,
    route.params.accountId,
    linkId.value,
    campaign.value,
    days.value,
  ],
  ([name]) => {
    if (name === SHORT_LINK_ROUTES.REPORT) load();
  },
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="t('SHORT_LINKS.REPORT.TITLE')"
    :description="t('SHORT_LINKS.REPORT.DESCRIPTION')"
    :class="EXACT_TEXT"
    stable-scrollbar
  >
    <div
      role="group"
      :aria-label="t('SHORT_LINKS.REPORT.PERIOD')"
      class="max-w-full"
    >
      <TabBar
        class="max-w-full"
        :tabs="periods"
        :initial-active-tab="periods.findIndex(({ key }) => key === days)"
        @tab-changed="days = $event.key"
      />
    </div>
    <p
      v-if="linkId || campaign"
      class="flex flex-wrap items-center mb-0 text-sm gap-x-3 gap-y-1 text-n-slate-12"
      data-testid="short-links-report-filter"
    >
      <span
        v-if="filterText"
        class="min-w-0 font-medium [overflow-wrap:anywhere]"
      >
        {{ filterText }}
      </span>
      <RouterLink
        :to="accountScopedRoute(SHORT_LINK_ROUTES.REPORT)"
        class="text-n-blue-11 hover:underline"
        data-testid="short-links-report-clear"
      >
        {{ t('SHORT_LINKS.REPORT.CLEAR_FILTER') }}
      </RouterLink>
    </p>

    <ListingState
      v-if="!report"
      :is-loading="isPending"
      :error="loadError"
      @retry="load"
    />
    <template v-else>
      <p
        class="mb-0 text-sm text-n-slate-11"
        data-testid="short-links-report-dates"
      >
        {{
          t('SHORT_LINKS.REPORT.DATES', {
            from: dateText(report.since, 'shortDate'),
            to: dateText(report.until, 'shortDate'),
          })
        }}
      </p>
      <ReportStatCards :cards="cards" />
      <p
        v-if="!report.total"
        class="mb-0 text-sm text-n-slate-11"
        data-testid="short-links-report-empty"
      >
        {{ t('SHORT_LINKS.REPORT.EMPTY') }}
      </p>
      <template v-else>
        <ReportDailyChart
          :title="t('SHORT_LINKS.REPORT.BY_DAY')"
          :series="series"
          :daily="report.by_day"
        />
        <ReportBreakdownList
          v-if="!linkId"
          :title="t('SHORT_LINKS.REPORT.TOP_LINKS')"
          :rows="topLinks"
        />
        <ReportBreakdownList
          v-if="!linkId && !campaign && topCampaigns.length"
          :title="t('SHORT_LINKS.REPORT.TOP_CAMPAIGNS')"
          :rows="topCampaigns"
        />
        <ReportBreakdownList
          :title="t('SHORT_LINKS.REPORT.SOURCES.TITLE')"
          :rows="sources"
          :note="t('SHORT_LINKS.REPORT.SOURCES.NOTE')"
        />
        <ReportBreakdownList
          :title="t('SHORT_LINKS.REPORT.DEVICES.TITLE')"
          :rows="devices"
        />
      </template>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('SHORT_LINKS.REPORT.NOTE') }}
      </p>
    </template>
  </CrmPageLayout>
</template>
