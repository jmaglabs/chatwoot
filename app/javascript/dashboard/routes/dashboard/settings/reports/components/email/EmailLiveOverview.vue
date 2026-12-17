<script setup>
// Visão geral with "E-mail" chosen: what is waiting for an answer right now
// and the email of the last 24 hours, instead of the chat cards.
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useLiveRefresh } from 'dashboard/composables/useLiveRefresh';
import EmailReportsAPI from 'dashboard/api/emailReports';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { browserTimeZone } from '../../../../crm/ads/helpers';
import ReportStatCards from '../sections/ReportStatCards.vue';
import ReportBreakdownList from '../sections/ReportBreakdownList.vue';
import {
  formatReportDuration,
  secondsSince,
} from '../../helpers/reportDurations';

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const { run, isPending } = useAbortableRequest();

const report = ref(null);
const loadError = ref(false);

const cards = computed(() => {
  if (!report.value) return [];
  const { awaiting, totals } = report.value;
  return [
    {
      key: 'awaiting',
      label: t('REPORT_SECTIONS.EMAIL_LIVE.AWAITING'),
      value: awaiting.count,
      tone: awaiting.count > 0 ? 'warning' : '',
      hint: awaiting.count
        ? t('REPORT_SECTIONS.EMAIL_LIVE.OLDEST', {
            time: formatReportDuration(
              secondsSince(awaiting.oldest_waiting_since),
              t
            ),
          })
        : '',
    },
    {
      key: 'received',
      label: t('REPORT_SECTIONS.EMAIL_LIVE.RECEIVED'),
      value: totals.received,
    },
    {
      key: 'sent',
      label: t('REPORT_SECTIONS.EMAIL_LIVE.SENT'),
      value: totals.sent,
    },
    {
      key: 'failed',
      label: t('REPORT_SECTIONS.EMAIL_LIVE.FAILED'),
      value: totals.failed,
      tone: totals.failed > 0 ? 'danger' : '',
    },
  ];
});

const inboxRows = computed(() =>
  (report.value?.by_inbox || []).map(inbox => ({
    key: inbox.id,
    title: inbox.name,
    subtitle: inbox.email,
    metrics: [
      {
        key: 'awaiting',
        label: t('REPORT_SECTIONS.EMAIL_LIVE.AWAITING'),
        value: inbox.awaiting,
      },
    ],
  }))
);

async function load() {
  loadError.value = false;
  try {
    const response = await run(signal =>
      EmailReportsAPI.get({ days: 1, time_zone: browserTimeZone() }, signal)
    );
    if (response) report.value = response.data;
  } catch {
    loadError.value = true;
  }
}

const { startRefetching } = useLiveRefresh(load);

onMounted(async () => {
  await load();
  startRefetching();
});
</script>

<template>
  <section class="flex flex-col min-w-0 gap-3" data-testid="email-live">
    <div class="flex flex-wrap items-baseline justify-between gap-x-3 gap-y-1">
      <h2 class="mb-0 text-lg font-medium text-n-slate-12">
        {{ t('REPORT_SECTIONS.EMAIL_LIVE.TITLE') }}
      </h2>
      <span class="text-sm text-n-slate-11">{{
        t('REPORT_SECTIONS.EMAIL_LIVE.LAST_24H')
      }}</span>
    </div>
    <Spinner v-if="isPending && !report" class="self-center" />
    <template v-else-if="loadError && !report">
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('REPORT_SECTIONS.ERROR') }}
      </p>
      <Button
        :label="t('REPORT_SECTIONS.RETRY')"
        class="self-start"
        @click="load()"
      />
    </template>
    <template v-else-if="report">
      <ReportStatCards :cards="cards" columns="sm:grid-cols-4" />
      <ReportBreakdownList
        v-if="inboxRows.length > 1"
        :title="t('REPORT_SECTIONS.EMAIL_LIVE.BY_INBOX')"
        :rows="inboxRows"
      />
      <RouterLink
        :to="accountScopedRoute('email_reports')"
        class="self-start text-sm font-medium no-underline text-n-blue-11 hover:underline"
      >
        {{ t('REPORT_SECTIONS.EMAIL_LIVE.OPEN_REPORT') }}
      </RouterLink>
    </template>
  </section>
</template>
