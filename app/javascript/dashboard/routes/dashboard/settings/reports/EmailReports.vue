<script setup>
// Reports › E-mail: email in and out of the email inboxes, answer times, what
// is waiting for an answer, per day, per inbox and per team member.
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import EmailReportsAPI from 'dashboard/api/emailReports';
import Button from 'dashboard/components-next/button/Button.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import BarChart from 'shared/components/charts/BarChart.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import { browserTimeZone } from '../../crm/ads/helpers';
import { WEBMAIL_ROUTES } from '../../webmail/helpers/folders';
import ReportHeader from './components/ReportHeader.vue';
import ReportStatCards from './components/sections/ReportStatCards.vue';
import ReportBreakdownList from './components/sections/ReportBreakdownList.vue';
import { formatReportDate } from './helpers/reportDates';
import { formatReportDuration, secondsSince } from './helpers/reportDurations';

const PERIODS = [7, 30, 90];
const EMAIL_CHANNEL = 'Channel::Email';

const { t, locale } = useI18n();
const store = useStore();
const { accountId, accountScopedRoute } = useAccount();
const { can } = usePolicy();
const { run, isPending } = useAbortableRequest();
const inboxes = useMapGetter('inboxes/getInboxes');

const days = ref(30);
const inboxId = ref('');
const report = ref(null);
const loadError = ref(false);

const duration = seconds => formatReportDuration(seconds, t);

const periodTabs = computed(() => [
  { key: 7, label: t('REPORT_SECTIONS.PERIODS.DAYS_7') },
  { key: 30, label: t('REPORT_SECTIONS.PERIODS.DAYS_30') },
  { key: 90, label: t('REPORT_SECTIONS.PERIODS.DAYS_90') },
]);

const inboxOptions = computed(() => [
  { value: '', label: t('REPORT_SECTIONS.EMAIL.ALL_INBOXES') },
  ...(inboxes.value || [])
    .filter(inbox => inbox.channel_type === EMAIL_CHANNEL)
    .map(inbox => ({ value: inbox.id, label: inbox.name })),
]);

const hasEmailInboxes = computed(
  () => !report.value || report.value.by_inbox.length > 0
);

const averageHint = count =>
  count
    ? t('REPORT_SECTIONS.EMAIL.TOTALS.AVERAGE_OF', { count })
    : t('REPORT_SECTIONS.EMAIL.TOTALS.NO_AVERAGE');

const totalCards = computed(() => {
  const totals = report.value?.totals;
  if (!totals) return [];
  return [
    {
      key: 'received',
      label: t('REPORT_SECTIONS.EMAIL.TOTALS.RECEIVED'),
      value: totals.received,
    },
    {
      key: 'sent',
      label: t('REPORT_SECTIONS.EMAIL.TOTALS.SENT'),
      value: totals.sent,
    },
    {
      key: 'threads',
      label: t('REPORT_SECTIONS.EMAIL.TOTALS.THREADS'),
      value: totals.threads,
    },
    {
      key: 'failed',
      label: t('REPORT_SECTIONS.EMAIL.TOTALS.FAILED'),
      value: totals.failed,
      tone: totals.failed > 0 ? 'danger' : '',
    },
    {
      key: 'first_response',
      label: t('REPORT_SECTIONS.EMAIL.TOTALS.FIRST_RESPONSE'),
      value: duration(totals.first_response_avg),
      hint: averageHint(totals.first_response_count),
    },
    {
      key: 'resolution',
      label: t('REPORT_SECTIONS.EMAIL.TOTALS.RESOLUTION'),
      value: duration(totals.resolution_avg),
      hint: averageHint(totals.resolution_count),
    },
  ];
});

const awaiting = computed(() => report.value?.awaiting);
const awaitingCount = computed(() => {
  const count = awaiting.value?.count || 0;
  return t('REPORT_SECTIONS.EMAIL.AWAITING.COUNT', { count }, count);
});
const oldestWaiting = computed(() =>
  duration(secondsSince(awaiting.value?.oldest_waiting_since))
);

const dailyChart = computed(() => {
  const daily = report.value?.daily || [];
  if (!daily.some(day => day.received || day.sent)) return null;
  return {
    categories: daily.map(day =>
      formatReportDate(
        new Date(`${day.date}T12:00:00`),
        locale.value,
        'dayMonthNumeric'
      )
    ),
    series: [
      {
        id: 'received',
        label: t('REPORT_SECTIONS.EMAIL.DAILY.RECEIVED'),
        color: 'rgb(var(--blue-9))',
        data: daily.map(day => day.received),
      },
      {
        id: 'sent',
        label: t('REPORT_SECTIONS.EMAIL.DAILY.SENT'),
        color: 'rgb(var(--teal-9))',
        data: daily.map(day => day.sent),
      },
    ],
  };
});

const inboxRows = computed(() =>
  (report.value?.by_inbox || []).map(inbox => ({
    key: inbox.id,
    title: inbox.name,
    subtitle: inbox.email,
    metrics: [
      {
        key: 'received',
        label: t('REPORT_SECTIONS.EMAIL.BY_INBOX.RECEIVED'),
        value: inbox.received,
      },
      {
        key: 'sent',
        label: t('REPORT_SECTIONS.EMAIL.BY_INBOX.SENT'),
        value: inbox.sent,
      },
      {
        key: 'awaiting',
        label: t('REPORT_SECTIONS.EMAIL.BY_INBOX.AWAITING'),
        value: inbox.awaiting,
      },
      {
        key: 'first_response',
        label: t('REPORT_SECTIONS.EMAIL.BY_INBOX.FIRST_RESPONSE'),
        value: duration(inbox.first_response_avg),
      },
    ],
  }))
);

const agentRows = computed(() =>
  (report.value?.by_agent || []).map(agent => ({
    key: agent.id,
    title: agent.name,
    metrics: [
      {
        key: 'replies',
        label: t('REPORT_SECTIONS.EMAIL.BY_AGENT.REPLIES'),
        value: agent.replies,
      },
      {
        key: 'threads',
        label: t('REPORT_SECTIONS.EMAIL.BY_AGENT.THREADS'),
        value: agent.threads,
      },
      {
        key: 'first_response',
        label: t('REPORT_SECTIONS.EMAIL.BY_AGENT.FIRST_RESPONSE'),
        value: duration(agent.first_response_avg),
      },
    ],
  }))
);

async function load() {
  loadError.value = false;
  try {
    const response = await run(signal =>
      EmailReportsAPI.get(
        {
          days: days.value,
          inbox_id: inboxId.value || undefined,
          time_zone: browserTimeZone(),
        },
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

watch([accountId, days, inboxId], load, { immediate: true });
onMounted(() => store.dispatch('inboxes/get'));
</script>

<template>
  <ReportHeader
    :header-title="t('REPORT_SECTIONS.EMAIL.TITLE')"
    :header-description="t('REPORT_SECTIONS.EMAIL.DESCRIPTION')"
    :show-channel-scope="false"
  />
  <div class="flex flex-col gap-4 pb-6">
    <div class="flex flex-wrap items-center min-w-0 gap-2">
      <TabBar
        :tabs="periodTabs"
        :initial-active-tab="PERIODS.indexOf(days)"
        @tab-changed="days = $event.key"
      />
      <Select
        v-if="inboxOptions.length > 2"
        v-model="inboxId"
        :options="inboxOptions"
        :aria-label="t('REPORT_SECTIONS.EMAIL.INBOX_FILTER')"
        class="max-w-full"
      />
    </div>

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

    <template v-if="report && hasEmailInboxes">
      <section
        class="flex flex-col gap-3 p-4 rounded-xl sm:flex-row sm:items-center bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
        data-testid="email-awaiting"
      >
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <span class="text-sm break-words text-n-slate-11">
            {{ t('REPORT_SECTIONS.EMAIL.AWAITING.TITLE') }}
          </span>
          <template v-if="awaiting.count">
            <span
              class="break-words text-heading-2 text-n-amber-11 tabular-nums"
            >
              {{ awaitingCount }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{
                t('REPORT_SECTIONS.EMAIL.AWAITING.OLDEST', {
                  time: oldestWaiting,
                })
              }}
            </span>
          </template>
          <span v-else class="break-words text-n-slate-12">
            {{ t('REPORT_SECTIONS.EMAIL.AWAITING.EMPTY') }}
          </span>
        </div>
        <RouterLink
          v-if="can('webmail_view')"
          :to="accountScopedRoute(WEBMAIL_ROUTES.DASHBOARD)"
          class="self-start text-sm font-medium no-underline sm:self-center text-n-blue-11 hover:underline"
        >
          {{ t('REPORT_SECTIONS.EMAIL.AWAITING.OPEN_WEBMAIL') }}
        </RouterLink>
      </section>

      <ReportStatCards :cards="totalCards" />

      <section
        v-if="dailyChart"
        class="flex flex-col min-w-0 gap-2 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
      >
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('REPORT_SECTIONS.EMAIL.DAILY.TITLE') }}
        </h2>
        <ul
          class="flex flex-wrap p-0 m-0 list-none gap-x-4 gap-y-1"
          data-testid="email-daily-legend"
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
              :aria-label="t('REPORT_SECTIONS.EMAIL.DAILY.TITLE')"
              :height="256"
              timeseries
            />
          </div>
        </div>
      </section>

      <ReportBreakdownList
        :title="t('REPORT_SECTIONS.EMAIL.BY_INBOX.TITLE')"
        :rows="inboxRows"
      />
      <ReportBreakdownList
        :title="t('REPORT_SECTIONS.EMAIL.BY_AGENT.TITLE')"
        :rows="agentRows"
        :empty-text="t('REPORT_SECTIONS.EMAIL.BY_AGENT.EMPTY')"
        :note="
          agentRows.length >= 20 ? t('REPORT_SECTIONS.EMAIL.BY_AGENT.NOTE') : ''
        "
      />
    </template>

    <Spinner v-if="isPending && !report" class="self-center" />
    <CrmEmptyState
      v-else-if="report && !hasEmailInboxes"
      icon="i-lucide-mail"
      :title="t('REPORT_SECTIONS.EMAIL.NO_INBOXES')"
      :hint="t('REPORT_SECTIONS.EMAIL.NO_INBOXES_HINT')"
    />
  </div>
</template>
