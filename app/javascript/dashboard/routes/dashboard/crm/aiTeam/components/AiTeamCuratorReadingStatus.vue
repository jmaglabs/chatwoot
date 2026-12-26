<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { formatUsd } from '../../../settings/crmAi/helpers';

// The reading to learn and rate of "Analisar período": how far it got while it
// runs (the daily round has no total to show), and the last one a person asked
// for once it ended, with its cost and why it stopped when it did.
const props = defineProps({
  running: { type: Boolean, default: false },
  lastRun: { type: Object, default: null },
});

const { t, locale } = useI18n();
const money = cents => formatUsd(cents, locale.value);
const number = value =>
  Number(value || 0).toLocaleString(locale.value.replace('_', '-'));

const askedIsRunning = computed(() => props.lastRun?.status === 'running');
const lastReading = computed(() =>
  props.lastRun && !askedIsRunning.value ? props.lastRun : null
);
// What was asked for in it: only one of the parts, or both.
const work = computed(() => {
  if (props.lastRun?.only === 'learn') return t('CRM_AI_TEAM.CURATOR.LEARN');
  if (props.lastRun?.only === 'evaluate')
    return t('CRM_AI_TEAM.CURATOR.EVALUATE');
  return t('CRM_AI_TEAM.CURATOR.LEARN_AND_EVALUATE');
});
const lastReadingText = computed(() => {
  const run = lastReading.value;
  if (!run) return '';
  const at = run.finished_at || run.started_at;
  return t(
    'CRM_AI_TEAM.CURATOR.LAST_READING',
    {
      read: number(run.read),
      requested: number(run.requested),
      amount: money(run.cost_cents),
      date: at
        ? new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
            dateStyle: 'short',
            timeStyle: 'short',
          }).format(new Date(at * 1000))
        : '',
    },
    Number(run.requested) || 0
  );
});

const STOPPED = {
  unauthorized: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.UNAUTHORIZED',
  payment_required: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.PAYMENT_REQUIRED',
  cost_cap: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.COST_CAP',
  budget: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.BUDGET',
  disabled: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.DISABLED',
  provider: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.PROVIDER',
  off: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.OFF',
  error: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.ERROR',
};
const stoppedText = computed(() => {
  const key = STOPPED[lastReading.value?.stopped];
  if (!key) return '';
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(key, { cap: money(lastReading.value.cap_cents) });
});
</script>

<template>
  <p
    v-if="running"
    role="status"
    class="flex items-center gap-2 m-0 text-sm text-n-slate-12"
    data-testid="ai-team-curator-running"
  >
    <Spinner :size="14" class="shrink-0" />
    <span class="min-w-0 break-words">
      <span v-if="askedIsRunning" class="block text-xs text-n-slate-11">
        {{ work }}
      </span>
      {{
        askedIsRunning
          ? t('CRM_AI_TEAM.CURATOR.PROGRESS', {
              read: number(lastRun.read),
              requested: number(lastRun.requested),
            })
          : t('CRM_AI_TEAM.CURATOR.RUNNING_DAILY')
      }}
    </span>
  </p>
  <div
    v-else-if="lastReading"
    class="flex flex-col gap-0.5 text-xs text-n-slate-11"
    data-testid="ai-team-curator-last"
  >
    <p class="m-0 break-words">{{ work }}</p>
    <p class="m-0 break-words">{{ lastReadingText }}</p>
    <p v-if="stoppedText" class="m-0 break-words text-n-amber-11">
      {{ stoppedText }}
    </p>
    <p v-if="lastReading.skipped" class="m-0 break-words">
      {{
        t(
          'CRM_AI_TEAM.CURATOR.SKIPPED',
          { count: number(lastReading.skipped) },
          lastReading.skipped
        )
      }}
    </p>
  </div>
</template>
