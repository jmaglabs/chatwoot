<script setup>
// Reports › IA: what the AI agents did with customers. Conversations handled,
// the ones solved without a person, handoffs to people and the actions taken.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { ATTENDANCE_PERMISSIONS } from 'dashboard/constants/permissions';
import AiReportsAPI from 'dashboard/api/aiReports';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import { browserTimeZone } from '../../crm/ads/helpers';
import ReportHeader from './components/ReportHeader.vue';
import ReportStatCards from './components/sections/ReportStatCards.vue';
import ReportBreakdownList from './components/sections/ReportBreakdownList.vue';
import ReportDailyChart from './components/sections/ReportDailyChart.vue';
import { formatReportDuration } from './helpers/reportDurations';
import { formatReportPercent } from './helpers/reportNumbers';

const PERIODS = [7, 30, 90];
const MAX_AGENTS = 20;
const REASONS = [
  'requested_by_ai',
  'customer_asked',
  'ai_unavailable',
  'reply_limit',
  'possible_spam',
  'possible_bot',
  'audio_unread',
  'photo_unread',
  'pdf_unread',
  'video_unread',
  'manual',
  'followup',
  'case_escalated',
  'tool_failed',
];
const ACTIONS = [
  'move_card',
  'open_case',
  'start_followup',
  'cancel_followup',
  'create_reminder',
  'add_label',
];

const { t, locale } = useI18n();
const { accountId, accountScopedRoute } = useAccount();
const { run, isPending } = useAbortableRequest();
const { can } = usePolicy();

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
  const resolvedRate = percent(totals.resolved_rate);
  return [
    {
      key: 'conversations',
      label: t('REPORT_SECTIONS.AI.TOTALS.CONVERSATIONS'),
      value: totals.conversations,
      hint: t('REPORT_SECTIONS.AI.TOTALS.CONVERSATIONS_HINT'),
    },
    {
      key: 'replies',
      label: t('REPORT_SECTIONS.AI.TOTALS.REPLIES'),
      value: totals.replies,
    },
    {
      key: 'resolved',
      label: t('REPORT_SECTIONS.AI.TOTALS.RESOLVED'),
      value: totals.resolved_without_human,
      hint: resolvedRate
        ? t('REPORT_SECTIONS.AI.TOTALS.RESOLVED_HINT', { rate: resolvedRate })
        : '',
    },
    {
      key: 'handoff_rate',
      label: t('REPORT_SECTIONS.AI.TOTALS.HANDOFF_RATE'),
      value: percent(totals.handoff_rate) ?? empty.value,
      hint: t('REPORT_SECTIONS.AI.TOTALS.HANDOFF_RATE_HINT'),
    },
  ];
});

const dailySeries = computed(() =>
  [
    ['conversations', 'rgb(var(--blue-9))'],
    ['replies', 'rgb(var(--violet-9))'],
    ['handoffs', 'rgb(var(--amber-9))'],
  ].map(([id, color]) => ({
    id,
    color,
    label: t(`REPORT_SECTIONS.AI.DAILY.${id.toUpperCase()}`),
  }))
);

const handoffs = computed(() => report.value?.handoffs);
const handoffCards = computed(() => {
  if (!handoffs.value) return [];
  const { total, attended, avg_time_to_attend: wait } = handoffs.value;
  const openNow = handoffs.value.open_now;
  return [
    {
      key: 'handoffs_total',
      label: t('REPORT_SECTIONS.AI.HANDOFFS.TOTAL'),
      value: total,
    },
    {
      key: 'handoffs_attended',
      label: t('REPORT_SECTIONS.AI.HANDOFFS.ATTENDED'),
      value: attended,
    },
    {
      key: 'handoffs_wait',
      label: t('REPORT_SECTIONS.AI.HANDOFFS.WAIT'),
      value: formatReportDuration(wait, t),
      hint: t('REPORT_SECTIONS.AI.HANDOFFS.WAIT_HINT'),
    },
    {
      key: 'handoffs_open',
      label: t('REPORT_SECTIONS.AI.HANDOFFS.OPEN_NOW'),
      value: openNow,
      hint: t('REPORT_SECTIONS.AI.HANDOFFS.OPEN_NOW_HINT'),
      // Someone still has to take these conversations.
      tone: openNow ? 'warning' : undefined,
    },
  ];
});

const reasonRows = computed(() =>
  REASONS.filter(reason => handoffs.value?.by_reason?.[reason]).map(reason => ({
    key: reason,
    title: t(`REPORT_SECTIONS.AI.HANDOFFS.REASONS.${reason.toUpperCase()}`),
    metrics: [
      {
        key: 'count',
        label: t('REPORT_SECTIONS.AI.HANDOFFS.COUNT'),
        value: handoffs.value.by_reason[reason],
      },
    ],
  }))
);

const actionCards = computed(() =>
  ACTIONS.map(action => ({
    key: `action_${action}`,
    label: t(`REPORT_SECTIONS.AI.ACTIONS.${action.toUpperCase()}`),
    value: report.value?.actions?.[action] || 0,
  }))
);

const agentRows = computed(() =>
  (report.value?.agents || []).map(agent => ({
    key: agent.id,
    title: agent.name,
    metrics: ['conversations', 'replies', 'handoffs', 'actions'].map(key => ({
      key,
      label: t(`REPORT_SECTIONS.AI.AGENTS.${key.toUpperCase()}`),
      value: agent[key],
    })),
  }))
);

const linkClass =
  'self-start text-sm font-medium no-underline text-n-blue-11 hover:underline';

async function load() {
  loadError.value = false;
  try {
    const response = await run(signal =>
      AiReportsAPI.get(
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
    :header-title="t('REPORT_SECTIONS.AI.TITLE')"
    :header-description="t('REPORT_SECTIONS.AI.DESCRIPTION')"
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

    <CrmEmptyState
      v-if="report && !report.agents_count"
      icon="i-lucide-bot"
      :title="t('REPORT_SECTIONS.AI.EMPTY')"
      :hint="t('REPORT_SECTIONS.AI.EMPTY_HINT')"
      class="!py-8"
    >
      <RouterLink
        :to="accountScopedRoute('crm_ai_agents_index')"
        :class="linkClass"
        class="!self-center"
      >
        {{ t('REPORT_SECTIONS.AI.OPEN_AGENTS') }}
      </RouterLink>
    </CrmEmptyState>

    <template v-else-if="report">
      <section class="flex flex-col min-w-0 gap-3" data-testid="ai-totals">
        <div class="flex flex-wrap items-baseline justify-between gap-x-3">
          <h2 class="mb-0 text-lg font-medium break-words text-n-slate-12">
            {{ t('REPORT_SECTIONS.AI.TOTALS.TITLE') }}
          </h2>
          <RouterLink
            :to="accountScopedRoute('crm_ai_agents_index')"
            :class="linkClass"
          >
            {{ t('REPORT_SECTIONS.AI.OPEN_AGENTS') }}
          </RouterLink>
        </div>
        <ReportStatCards :cards="totalCards" columns="lg:grid-cols-4" />
        <ReportDailyChart
          :title="t('REPORT_SECTIONS.AI.DAILY.TITLE')"
          :series="dailySeries"
          :daily="report.daily"
        />
      </section>

      <section class="flex flex-col min-w-0 gap-3" data-testid="ai-handoffs">
        <div class="flex flex-wrap items-baseline justify-between gap-x-3">
          <h2 class="mb-0 text-lg font-medium break-words text-n-slate-12">
            {{ t('REPORT_SECTIONS.AI.HANDOFFS.TITLE') }}
          </h2>
          <RouterLink
            v-if="can(ATTENDANCE_PERMISSIONS)"
            data-testid="ai-open-alerts"
            :to="
              accountScopedRoute(
                'crm_attendance',
                {},
                { tab: 'guidance', type: 'handoff' }
              )
            "
            :class="linkClass"
          >
            {{ t('REPORT_SECTIONS.AI.OPEN_ALERTS') }}
          </RouterLink>
        </div>
        <ReportStatCards :cards="handoffCards" columns="lg:grid-cols-4" />
        <ReportBreakdownList
          :title="t('REPORT_SECTIONS.AI.HANDOFFS.BY_REASON')"
          :rows="reasonRows"
          :empty-text="t('REPORT_SECTIONS.AI.HANDOFFS.EMPTY')"
        />
      </section>

      <section class="flex flex-col min-w-0 gap-3" data-testid="ai-actions">
        <div class="flex flex-wrap items-baseline justify-between gap-x-3">
          <h2 class="mb-0 text-lg font-medium break-words text-n-slate-12">
            {{ t('REPORT_SECTIONS.AI.ACTIONS.TITLE') }}
          </h2>
          <RouterLink
            v-if="can(ATTENDANCE_PERMISSIONS)"
            data-testid="ai-open-cases"
            :to="
              accountScopedRoute(
                'crm_attendance',
                {},
                { tab: 'guidance', type: 'case' }
              )
            "
            :class="linkClass"
          >
            {{ t('REPORT_SECTIONS.AI.OPEN_CASES') }}
          </RouterLink>
        </div>
        <ReportStatCards :cards="actionCards" columns="lg:grid-cols-4" />
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('REPORT_SECTIONS.AI.ACTIONS.NOTE') }}
        </p>
      </section>

      <ReportBreakdownList
        :title="t('REPORT_SECTIONS.AI.AGENTS.TITLE')"
        :rows="agentRows"
        :empty-text="t('REPORT_SECTIONS.AI.AGENTS.EMPTY')"
        :note="
          agentRows.length >= MAX_AGENTS
            ? t('REPORT_SECTIONS.AI.AGENTS.NOTE')
            : ''
        "
      />
    </template>

    <Spinner v-if="isPending && !report" class="self-center" />
  </div>
</template>
