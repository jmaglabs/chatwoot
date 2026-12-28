<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmKnowledgeLearningAPI from 'dashboard/api/crmKnowledgeLearning';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { formatUsd } from '../../../settings/crmAi/helpers';
import { apiError, workLabel } from '../helpers';

// The reading of "Analisar período" that learns, rates and looks for what is left:
// how far it got while it runs, with "Cancelar" (the daily round has no total to show
// and is not cancelled here), and the last one a person asked for once it ended,
// with its cost and why it stopped when it did.
const props = defineProps({
  running: { type: Boolean, default: false },
  lastRun: { type: Object, default: null },
});

const emit = defineEmits(['cancelled']);

const { t, locale } = useI18n();
const isCancelling = ref(false);
const money = cents => formatUsd(cents, locale.value);
const number = value =>
  Number(value || 0).toLocaleString(locale.value.replace('_', '-'));

const askedIsRunning = computed(() => props.lastRun?.status === 'running');
const lastReading = computed(() =>
  props.lastRun && !askedIsRunning.value ? props.lastRun : null
);
// What was asked for in it: one of the parts, some or all.
const work = computed(() =>
  workLabel(t, {
    only: props.lastRun?.only,
    pending: Boolean(props.lastRun?.pending),
  })
);
// What it found about what is left to do (none: it was not asked to).
const pendingTexts = computed(() => {
  const { analysed = 0, failed = 0 } = props.lastRun?.pending || {};
  if (!props.lastRun?.pending) return [];
  const texts = [
    t(
      'CRM_AI_TEAM.CURATOR.PENDING_READING.DONE',
      { count: number(analysed) },
      analysed
    ),
  ];
  if (failed)
    texts.push(
      t(
        'CRM_AI_TEAM.CURATOR.PENDING_READING.FAILED',
        { count: number(failed) },
        failed
      )
    );
  return texts;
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
  no_answer: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.NO_ANSWER',
  cost_cap: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.COST_CAP',
  budget: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.BUDGET',
  disabled: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.DISABLED',
  provider: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.PROVIDER',
  off: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.OFF',
  error: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.ERROR',
  cancelled: 'CRM_AI_TEAM.CURATOR.READING_STOPPED.CANCELLED',
};
const stoppedText = computed(() => {
  const key = STOPPED[lastReading.value?.stopped];
  if (!key) return '';
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(key, { cap: money(lastReading.value.cap_cents) });
});

// The conversation being read ends first.
const cancel = async () => {
  isCancelling.value = true;
  try {
    await CrmKnowledgeLearningAPI.cancel();
    emit('cancelled');
  } catch (error) {
    useAlert(apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR')));
  } finally {
    isCancelling.value = false;
  }
};
</script>

<template>
  <div
    v-if="running"
    role="status"
    class="flex flex-wrap items-center justify-between min-w-0 gap-2 text-sm text-n-slate-12"
    data-testid="ai-team-curator-running"
  >
    <span class="flex items-center min-w-0 gap-2">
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
        <template v-if="askedIsRunning">
          <span
            v-for="text in pendingTexts"
            :key="text"
            class="block text-xs text-n-slate-11"
          >
            {{ text }}
          </span>
          <span
            v-if="lastRun.cancelling"
            class="block text-xs text-n-amber-11"
            data-testid="ai-team-curator-cancelling"
          >
            {{ t('CRM_AI_TEAM.CURATOR.CANCELLING') }}
          </span>
        </template>
      </span>
    </span>
    <Button
      v-if="askedIsRunning && !lastRun.cancelling"
      :label="t('CRM_AI_TEAM.CURATOR.CANCEL_READING')"
      variant="faded"
      color="ruby"
      size="sm"
      type="button"
      class="shrink-0"
      :is-loading="isCancelling"
      data-testid="ai-team-curator-cancel"
      @click="cancel"
    />
  </div>
  <div
    v-else-if="lastReading"
    class="flex flex-col gap-0.5 text-xs text-n-slate-11"
    data-testid="ai-team-curator-last"
  >
    <p class="m-0 break-words">{{ work }}</p>
    <p class="m-0 break-words">{{ lastReadingText }}</p>
    <p v-for="text in pendingTexts" :key="text" class="m-0 break-words">
      {{ text }}
    </p>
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
