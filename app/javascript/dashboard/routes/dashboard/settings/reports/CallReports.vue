<script setup>
// Reports › Ligações: WhatsApp calls received and made by the team. Answered,
// unanswered, length and who took them. Without any call it explains how to
// turn calls on instead of showing zeros.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { usePolicy } from 'dashboard/composables/usePolicy';
import CallReportsAPI from 'dashboard/api/callReports';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import { browserTimeZone } from '../../crm/ads/helpers';
import { CALL_LOG_ROUTE } from '../../callLog/callLog.routes';
import ReportHeader from './components/ReportHeader.vue';
import ReportStatCards from './components/sections/ReportStatCards.vue';
import ReportBreakdownList from './components/sections/ReportBreakdownList.vue';
import ReportDailyChart from './components/sections/ReportDailyChart.vue';
import { formatReportDuration } from './helpers/reportDurations';
import { formatReportPercent } from './helpers/reportNumbers';

const PERIODS = [7, 30, 90];
const MAX_AGENTS = 20;

const { t, locale } = useI18n();
const { accountId, accountScopedRoute } = useAccount();
const { can } = usePolicy();
const { run, isPending } = useAbortableRequest();

const days = ref(30);
const report = ref(null);
const loadError = ref(false);

const duration = seconds => formatReportDuration(seconds, t);

const periodTabs = computed(() => [
  { key: 7, label: t('REPORT_SECTIONS.PERIODS.DAYS_7') },
  { key: 30, label: t('REPORT_SECTIONS.PERIODS.DAYS_30') },
  { key: 90, label: t('REPORT_SECTIONS.PERIODS.DAYS_90') },
]);

const totalCards = computed(() => {
  const totals = report.value?.totals;
  if (!totals) return [];
  const answerRate = formatReportPercent(totals.answer_rate, locale.value);
  const cards = [
    {
      key: 'calls',
      label: t('REPORT_SECTIONS.CALLS.TOTALS.CALLS'),
      value: totals.calls,
      hint: t('REPORT_SECTIONS.CALLS.TOTALS.CALLS_HINT', {
        inbound: totals.inbound,
        outbound: totals.outbound,
      }),
    },
    {
      key: 'answered',
      label: t('REPORT_SECTIONS.CALLS.TOTALS.ANSWERED'),
      value: totals.answered,
      hint: answerRate
        ? t('REPORT_SECTIONS.CALLS.TOTALS.ANSWERED_HINT', { rate: answerRate })
        : '',
    },
    {
      key: 'missed',
      label: t('REPORT_SECTIONS.CALLS.TOTALS.MISSED'),
      value: totals.missed,
      hint: t('REPORT_SECTIONS.CALLS.TOTALS.MISSED_HINT'),
    },
    {
      key: 'rejected',
      label: t('REPORT_SECTIONS.CALLS.TOTALS.REJECTED'),
      value: totals.rejected,
    },
    {
      key: 'avg_duration',
      label: t('REPORT_SECTIONS.CALLS.TOTALS.AVG_DURATION'),
      value: duration(totals.avg_duration),
      hint: t('REPORT_SECTIONS.CALLS.TOTALS.AVG_DURATION_HINT'),
    },
    {
      key: 'total_duration',
      label: t('REPORT_SECTIONS.CALLS.TOTALS.TOTAL_DURATION'),
      value: duration(totals.total_duration),
    },
  ];
  // Failures and live calls only show up when there is one.
  if (totals.failed) {
    cards.push({
      key: 'failed',
      label: t('REPORT_SECTIONS.CALLS.TOTALS.FAILED'),
      value: totals.failed,
      tone: 'danger',
    });
  }
  if (totals.live_now) {
    cards.push({
      key: 'live_now',
      label: t('REPORT_SECTIONS.CALLS.TOTALS.LIVE_NOW'),
      value: totals.live_now,
      tone: 'warning',
    });
  }
  return cards;
});

const directionRows = computed(() =>
  ['inbound', 'outbound']
    .filter(direction => report.value?.[direction])
    .map(direction => {
      const values = report.value[direction];
      const key = direction.toUpperCase();
      return {
        key: direction,
        title: t(`REPORT_SECTIONS.CALLS.DIRECTIONS.${key}`),
        subtitle: t(`REPORT_SECTIONS.CALLS.DIRECTIONS.${key}_HINT`),
        metrics: ['calls', 'answered', 'missed', 'rejected'].map(metric => ({
          key: metric,
          label: t(`REPORT_SECTIONS.CALLS.DIRECTIONS.${metric.toUpperCase()}`),
          value: values[metric],
        })),
      };
    })
);

const dailySeries = computed(() =>
  [
    ['inbound', 'rgb(var(--blue-9))'],
    ['outbound', 'rgb(var(--teal-9))'],
    ['missed', 'rgb(var(--amber-9))'],
  ].map(([id, color]) => ({
    id,
    color,
    label: t(`REPORT_SECTIONS.CALLS.DAILY.${id.toUpperCase()}`),
  }))
);

const agentRows = computed(() =>
  (report.value?.agents || []).map(agent => ({
    key: agent.id,
    title: agent.name,
    metrics: [
      {
        key: 'calls',
        label: t('REPORT_SECTIONS.CALLS.AGENTS.CALLS'),
        value: agent.calls,
      },
      {
        key: 'answered',
        label: t('REPORT_SECTIONS.CALLS.AGENTS.ANSWERED'),
        value: agent.answered,
      },
      {
        key: 'outbound',
        label: t('REPORT_SECTIONS.CALLS.AGENTS.OUTBOUND'),
        value: agent.outbound,
      },
      {
        key: 'avg_duration',
        label: t('REPORT_SECTIONS.CALLS.AGENTS.AVG_DURATION'),
        value: duration(agent.avg_duration),
      },
    ],
  }))
);

// Twilio calls with a call menu, by path of keys ("1 · Vendas › 2 · Suporte"). Voicemail and forwarded only show
// up when some path has one, so a menu without them does not show columns of zeros.
const MENU_METRICS = ['calls', 'answered', 'missed', 'voicemail', 'forwarded'];
const menuRows = computed(() => {
  const rows = report.value?.menu_options || [];
  const metrics = MENU_METRICS.filter(
    metric =>
      !['voicemail', 'forwarded'].includes(metric) ||
      rows.some(row => row[metric])
  );
  return rows.map(row => ({
    key: row.path || '',
    title: row.path || t('CALL_MENUS.REPORT.NO_CHOICE'),
    metrics: metrics.map(metric => ({
      key: metric,
      label: t(`CALL_MENUS.REPORT.${metric.toUpperCase()}`),
      value: row[metric],
    })),
  }));
});

const linkClass =
  'self-center text-sm font-medium no-underline text-n-blue-11 hover:underline';

async function load() {
  loadError.value = false;
  try {
    const response = await run(signal =>
      CallReportsAPI.get(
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
    :header-title="t('REPORT_SECTIONS.CALLS.TITLE')"
    :header-description="t('REPORT_SECTIONS.CALLS.DESCRIPTION')"
    :show-channel-scope="false"
  >
    <RouterLink
      v-if="can('call_view')"
      :to="accountScopedRoute(CALL_LOG_ROUTE)"
      :class="linkClass"
    >
      {{ t('CALL_LOG.OPEN_LIST') }}
    </RouterLink>
  </ReportHeader>
  <div class="flex flex-col gap-6 pb-6">
    <TabBar
      v-if="!report || report.ever"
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

    <CrmEmptyState
      v-if="report && !report.ever"
      icon="i-lucide-phone"
      :title="t('REPORT_SECTIONS.CALLS.EMPTY')"
      :hint="t('REPORT_SECTIONS.CALLS.EMPTY_HINT')"
      class="!py-8"
    >
      <RouterLink
        :to="accountScopedRoute('settings_inbox_list')"
        :class="linkClass"
      >
        {{ t('REPORT_SECTIONS.CALLS.OPEN_INBOXES') }}
      </RouterLink>
    </CrmEmptyState>

    <template v-else-if="report">
      <ReportStatCards :cards="totalCards" data-testid="calls-totals" />
      <ReportDailyChart
        :title="t('REPORT_SECTIONS.CALLS.DAILY.TITLE')"
        :series="dailySeries"
        :daily="report.daily"
      />
      <ReportBreakdownList
        :title="t('REPORT_SECTIONS.CALLS.DIRECTIONS.TITLE')"
        :rows="directionRows"
      />
      <ReportBreakdownList
        :title="t('REPORT_SECTIONS.CALLS.AGENTS.TITLE')"
        :rows="agentRows"
        :empty-text="t('REPORT_SECTIONS.CALLS.AGENTS.EMPTY')"
        :note="
          agentRows.length >= MAX_AGENTS
            ? t('REPORT_SECTIONS.CALLS.AGENTS.NOTE')
            : ''
        "
      />
      <ReportBreakdownList
        v-if="menuRows.length"
        :title="t('CALL_MENUS.REPORT.TITLE')"
        :rows="menuRows"
        :note="t('CALL_MENUS.REPORT.NOTE')"
        data-testid="calls-menu-options"
      />
    </template>

    <Spinner v-if="isPending && !report" class="self-center" />
  </div>
</template>
