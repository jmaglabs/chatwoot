<script setup>
// Reports › Vendas: the funnels (cards created, won and lost, stage by stage),
// where the leads come from and how far they went, and what the ads brought.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import SalesReportsAPI from 'dashboard/api/salesReports';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import BarChart from 'shared/components/charts/BarChart.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import {
  browserTimeZone,
  formatMoney,
  formatReturn,
} from '../../crm/ads/helpers';
import { ROUTES as FUNNEL_ROUTES } from '../../crm/funnels/helpers/constants';
import { formatCents } from '../../crm/goals/helpers';
import ReportHeader from './components/ReportHeader.vue';
import ReportStatCards from './components/sections/ReportStatCards.vue';
import ReportBreakdownList from './components/sections/ReportBreakdownList.vue';
import ReportFunnelCard from './components/sections/ReportFunnelCard.vue';
import { formatReportDate } from './helpers/reportDates';
import { formatReportDuration } from './helpers/reportDurations';
import { formatReportPercent, shareOf } from './helpers/reportNumbers';

const PERIODS = [7, 30, 90];
const MAX_FUNNELS = 10;

const { t, locale } = useI18n();
const { accountId, accountScopedRoute } = useAccount();
const { run, isPending } = useAbortableRequest();

const days = ref(30);
const report = ref(null);
const loadError = ref(false);

const empty = computed(() => t('REPORT_SECTIONS.DURATION.EMPTY'));
const percent = rate => formatReportPercent(rate, locale.value);

const periodTabs = computed(() => [
  { key: 7, label: t('REPORT_SECTIONS.PERIODS.DAYS_7') },
  { key: 30, label: t('REPORT_SECTIONS.PERIODS.DAYS_30') },
  { key: 90, label: t('REPORT_SECTIONS.PERIODS.DAYS_90') },
]);

const totalCards = computed(() => {
  const totals = report.value?.totals;
  if (!totals) return [];
  return [
    {
      key: 'created',
      label: t('REPORT_SECTIONS.SALES.TOTALS.CREATED'),
      value: totals.created,
    },
    {
      key: 'open',
      label: t('REPORT_SECTIONS.SALES.TOTALS.OPEN'),
      value: totals.open,
    },
    {
      key: 'won',
      label: t('REPORT_SECTIONS.SALES.TOTALS.WON'),
      value: totals.won,
    },
    {
      key: 'lost',
      label: t('REPORT_SECTIONS.SALES.TOTALS.LOST'),
      value: totals.lost,
    },
    {
      key: 'win_rate',
      label: t('REPORT_SECTIONS.SALES.TOTALS.WIN_RATE'),
      value: percent(totals.win_rate) ?? empty.value,
      hint: t('REPORT_SECTIONS.SALES.TOTALS.WIN_RATE_HINT'),
    },
    {
      key: 'time_to_win',
      label: t('REPORT_SECTIONS.SALES.TOTALS.TIME_TO_WIN'),
      value: formatReportDuration(totals.avg_time_to_win, t),
      hint: t('REPORT_SECTIONS.SALES.TOTALS.TIME_TO_WIN_HINT'),
    },
  ];
});

const dailyChart = computed(() => {
  const daily = report.value?.daily || [];
  if (!daily.some(day => day.leads || day.created || day.won)) return null;
  const serie = (id, color) => ({
    id,
    label: t(`REPORT_SECTIONS.SALES.DAILY.${id.toUpperCase()}`),
    color,
    data: daily.map(day => day[id]),
  });
  return {
    categories: daily.map(day =>
      formatReportDate(
        new Date(`${day.date}T12:00:00`),
        locale.value,
        'dayMonthNumeric'
      )
    ),
    series: [
      serie('leads', 'rgb(var(--blue-9))'),
      serie('created', 'rgb(var(--violet-9))'),
      serie('won', 'rgb(var(--teal-9))'),
    ],
  };
});

const funnels = computed(() => report.value?.funnels || []);

const leads = computed(() => report.value?.leads);
const shareHint = part => {
  const rate = percent(shareOf(part, leads.value.total));
  return rate ? t('REPORT_SECTIONS.SALES.LEADS.SHARE', { rate }) : '';
};

const customersHint = count =>
  count
    ? t('REPORT_SECTIONS.SALES.LEADS.ORIGIN_CUSTOMERS', { count }, count)
    : '';
const originCard = (key, origin) => ({
  key: `origin_${key}`,
  label: t(`REPORT_SECTIONS.SALES.LEADS.ORIGIN_${key.toUpperCase()}`),
  value: leads.value.by_origin[origin] || 0,
  hint: customersHint(leads.value.customers_by_origin?.[origin]),
});

const leadCards = computed(() => {
  if (!leads.value) return [];
  const { total, with_deal: withDeal, won, customers = 0 } = leads.value;
  return [
    {
      key: 'leads_total',
      label: t('REPORT_SECTIONS.SALES.LEADS.TOTAL'),
      value: total,
      hint: t('REPORT_SECTIONS.SALES.LEADS.TOTAL_HINT'),
    },
    {
      key: 'leads_with_deal',
      label: t('REPORT_SECTIONS.SALES.LEADS.WITH_DEAL'),
      value: withDeal,
      hint: shareHint(withDeal),
    },
    {
      key: 'leads_won',
      label: t('REPORT_SECTIONS.SALES.LEADS.WON'),
      value: won,
      hint: shareHint(won),
    },
    {
      key: 'leads_customers',
      label: t('REPORT_SECTIONS.SALES.LEADS.CUSTOMERS'),
      value: customers,
      hint: shareHint(customers),
    },
    originCard('rule', 'rule'),
    originCard('source', 'lead_source'),
    originCard('manual', 'manual'),
    originCard('prospector', 'prospector'),
  ];
});

// The open leads now, whatever the period: what is late and what may close.
const pipelineCards = computed(() => {
  const pipeline = leads.value?.pipeline;
  if (!pipeline) return [];
  const money = cents => formatCents(cents || 0, locale.value);
  return [
    {
      key: 'pipeline_open',
      label: t('REPORT_SECTIONS.SALES.PIPELINE.OPEN'),
      value: pipeline.open,
    },
    {
      key: 'pipeline_overdue',
      label: t('REPORT_SECTIONS.SALES.PIPELINE.OVERDUE'),
      value: pipeline.overdue,
      hint: t('REPORT_SECTIONS.SALES.PIPELINE.OVERDUE_HINT'),
    },
    {
      key: 'pipeline_without_next_step',
      label: t('REPORT_SECTIONS.SALES.PIPELINE.WITHOUT_NEXT_STEP'),
      value: pipeline.without_next_step,
    },
    {
      key: 'pipeline_estimated',
      label: t('REPORT_SECTIONS.SALES.PIPELINE.ESTIMATED'),
      value: money(pipeline.estimated_cents),
      hint: t('REPORT_SECTIONS.SALES.PIPELINE.ESTIMATED_HINT'),
    },
    {
      key: 'pipeline_closing',
      label: t('REPORT_SECTIONS.SALES.PIPELINE.CLOSING'),
      value: money(pipeline.closing_cents),
      hint: t('REPORT_SECTIONS.SALES.PIPELINE.CLOSING_HINT'),
    },
  ];
});

const originRows = (rows, removedKey) =>
  (rows || []).map((row, index) => ({
    key: row.id ?? `removed-${index}`,
    title: row.name || t(removedKey),
    metrics: [
      {
        key: 'count',
        label: t('REPORT_SECTIONS.SALES.LEADS.COUNT'),
        value: row.count,
      },
    ],
  }));

const ruleRows = computed(() =>
  originRows(leads.value?.by_rule, 'REPORT_SECTIONS.SALES.LEADS.REMOVED_RULE')
);
const sourceRows = computed(() =>
  originRows(
    leads.value?.by_source,
    'REPORT_SECTIONS.SALES.LEADS.REMOVED_SOURCE'
  )
);

const ads = computed(() => report.value?.ads);
const adCards = computed(() => {
  if (!ads.value) return [];
  return ['ads', 'clicks', 'contacts', 'leads', 'deals', 'won'].map(key => ({
    key: `ads_${key}`,
    label: t(`REPORT_SECTIONS.SALES.ADS.${key.toUpperCase()}`),
    value: ads.value[key],
  }));
});

// Spend and return of the ads, one row of cards per currency. The API only
// sends it to administrators of an account with ad accounts.
const adSpendCards = computed(() =>
  (report.value?.ad_spend || []).map(row => ({
    currency: row.currency,
    cards: [
      {
        key: 'ads_spend',
        label: t('REPORT_SECTIONS.SALES.ADS.SPEND'),
        value: formatMoney(row.spend, row.currency, locale.value),
      },
      {
        key: 'ads_revenue',
        label: t('REPORT_SECTIONS.SALES.ADS.REVENUE'),
        value: formatMoney(row.revenue, row.currency, locale.value),
      },
      {
        key: 'ads_return',
        label: t('REPORT_SECTIONS.SALES.ADS.RETURN'),
        value:
          row.return === null
            ? empty.value
            : formatReturn(row.return, locale.value),
      },
    ],
  }))
);

const linkClass =
  'self-start text-sm font-medium no-underline text-n-blue-11 hover:underline';

async function load() {
  loadError.value = false;
  try {
    const response = await run(signal =>
      SalesReportsAPI.get(
        { days: days.value, time_zone: browserTimeZone() },
        signal
      )
    );
    if (response) report.value = response.data;
  } catch {
    // Old numbers under the new period tab would read as the new period.
    report.value = null;
    loadError.value = true;
  }
}

watch([accountId, days], load, { immediate: true });
</script>

<template>
  <ReportHeader
    :header-title="t('REPORT_SECTIONS.SALES.TITLE')"
    :header-description="t('REPORT_SECTIONS.SALES.DESCRIPTION')"
    :show-channel-scope="false"
  />
  <div class="flex flex-col gap-6 pb-6">
    <TabBar
      :tabs="periodTabs"
      :initial-active-tab="PERIODS.indexOf(days)"
      class="self-start"
      @tab-changed="days = $event.key"
    />

    <div
      v-if="loadError"
      class="flex flex-col items-start gap-2"
      data-testid="report-load-error"
    >
      <p role="alert" class="mb-0 text-sm break-words text-n-ruby-11">
        {{ t('REPORT_SECTIONS.ERROR') }}
      </p>
      <Button :label="t('REPORT_SECTIONS.RETRY')" @click="load()" />
    </div>

    <template v-if="report">
      <section class="flex flex-col min-w-0 gap-3" data-testid="sales-funnels">
        <h2 class="mb-0 text-lg font-medium break-words text-n-slate-12">
          {{ t('REPORT_SECTIONS.SALES.TOTALS.TITLE') }}
        </h2>
        <template v-if="report.funnels_count">
          <ReportStatCards :cards="totalCards" />

          <section
            v-if="dailyChart"
            class="flex flex-col min-w-0 gap-2 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
          >
            <h3 class="mb-0 text-base font-medium text-n-slate-12">
              {{ t('REPORT_SECTIONS.SALES.DAILY.TITLE') }}
            </h3>
            <ul
              class="flex flex-wrap p-0 m-0 list-none gap-x-4 gap-y-1"
              data-testid="sales-daily-legend"
            >
              <li
                v-for="serie in dailyChart.series"
                :key="serie.id"
                class="flex items-center gap-1.5 text-xs text-n-slate-11"
              >
                <span
                  class="inline-block rounded-sm size-2.5 flex-shrink-0"
                  :style="{ backgroundColor: serie.color }"
                />
                {{ serie.label }}
              </li>
            </ul>
            <div class="w-full min-w-0 overflow-x-auto">
              <div class="h-64 min-w-[32rem]">
                <BarChart
                  :data="dailyChart"
                  :aria-label="t('REPORT_SECTIONS.SALES.DAILY.TITLE')"
                  :height="256"
                  timeseries
                />
              </div>
            </div>
          </section>

          <h2
            class="mt-2 mb-0 text-base font-medium break-words text-n-slate-12"
          >
            {{ t('REPORT_SECTIONS.SALES.FUNNELS.TITLE') }}
          </h2>
          <ReportFunnelCard
            v-for="funnel in funnels"
            :key="funnel.id"
            :funnel="funnel"
          />
          <p
            v-if="report.funnels_count > MAX_FUNNELS"
            class="mb-0 text-xs break-words text-n-slate-11"
          >
            {{ t('REPORT_SECTIONS.SALES.FUNNELS.NOTE') }}
          </p>
        </template>
        <CrmEmptyState
          v-else
          icon="i-lucide-square-kanban"
          :title="t('REPORT_SECTIONS.SALES.FUNNELS.EMPTY')"
          :hint="t('REPORT_SECTIONS.SALES.FUNNELS.EMPTY_HINT')"
          class="!py-8"
        >
          <RouterLink
            :to="accountScopedRoute(FUNNEL_ROUTES.INDEX)"
            :class="linkClass"
            class="!self-center"
          >
            {{ t('REPORT_SECTIONS.SALES.FUNNELS.OPEN_FUNNELS') }}
          </RouterLink>
        </CrmEmptyState>
      </section>

      <section class="flex flex-col min-w-0 gap-3" data-testid="sales-leads">
        <div class="flex flex-wrap items-baseline justify-between gap-x-3">
          <h2 class="mb-0 text-lg font-medium break-words text-n-slate-12">
            {{ t('REPORT_SECTIONS.SALES.LEADS.TITLE') }}
          </h2>
          <RouterLink
            :to="accountScopedRoute('leads_dashboard_index', {}, { page: 1 })"
            :class="linkClass"
          >
            {{ t('REPORT_SECTIONS.SALES.LEADS.OPEN_LEADS') }}
          </RouterLink>
        </div>
        <ReportStatCards :cards="leadCards" />
        <template v-if="pipelineCards.length">
          <h3
            class="mt-2 mb-0 text-base font-medium break-words text-n-slate-12"
          >
            {{ t('REPORT_SECTIONS.SALES.PIPELINE.TITLE') }}
          </h3>
          <ReportStatCards
            :cards="pipelineCards"
            data-testid="sales-pipeline"
          />
        </template>
        <ReportBreakdownList
          :title="t('REPORT_SECTIONS.SALES.LEADS.BY_RULE')"
          :rows="ruleRows"
          :empty-text="t('REPORT_SECTIONS.SALES.LEADS.EMPTY_RULE')"
        />
        <ReportBreakdownList
          :title="t('REPORT_SECTIONS.SALES.LEADS.BY_SOURCE')"
          :rows="sourceRows"
          :empty-text="t('REPORT_SECTIONS.SALES.LEADS.EMPTY_SOURCE')"
        />
      </section>

      <section class="flex flex-col min-w-0 gap-3" data-testid="sales-ads">
        <div class="flex flex-wrap items-baseline justify-between gap-x-3">
          <h2 class="mb-0 text-lg font-medium break-words text-n-slate-12">
            {{ t('REPORT_SECTIONS.SALES.ADS.TITLE') }}
          </h2>
          <RouterLink :to="accountScopedRoute('crm_ads')" :class="linkClass">
            {{ t('REPORT_SECTIONS.SALES.ADS.OPEN_ADS') }}
          </RouterLink>
        </div>
        <ReportStatCards
          v-for="row in adSpendCards"
          :key="row.currency"
          :cards="row.cards"
          columns="max-[359px]:grid-cols-1 sm:grid-cols-3"
          data-testid="sales-ad-spend"
        />
        <ReportStatCards v-if="ads" :cards="adCards" />
        <p
          v-if="ads || adSpendCards.length"
          class="mb-0 text-xs break-words text-n-slate-11"
        >
          {{
            adSpendCards.length
              ? t('REPORT_SECTIONS.SALES.ADS.MONEY_NOTE')
              : t('REPORT_SECTIONS.SALES.ADS.NOTE')
          }}
        </p>
        <p v-else class="mb-0 text-sm break-words text-n-slate-11">
          {{ t('REPORT_SECTIONS.SALES.ADS.EMPTY') }}
        </p>
      </section>
    </template>

    <Spinner v-if="isPending && !report" class="self-center" />
  </div>
</template>
