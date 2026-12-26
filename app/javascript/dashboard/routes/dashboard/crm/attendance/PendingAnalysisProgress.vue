<script setup>
import { computed, onBeforeUnmount, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import Button from 'dashboard/components-next/button/Button.vue';
import { formatUsd } from '../../settings/crmAi/helpers';
import { skipText } from '../aiAgents/backgroundRuns';
import { requestErrorText } from './pendingAnalysis';

// The run that looks for what is left to do (administrators): how far it is,
// what it cost so far and "Cancelar" while it runs; how it ended, once,
// after it finishes. Checks again every few seconds while it runs.
defineProps({ title: { type: String, default: '' } });
const emit = defineEmits(['finished']);

const POLL_MS = 5000;
const DISMISSED_KEY = 'crm-pending-analysis-dismissed';

const { t, locale } = useI18n();
const run = ref(null);
const isCancelling = ref(false);
const dismissed = ref(Number(sessionStorage.getItem(DISMISSED_KEY)) || 0);

const isRunning = computed(() => run.value?.status === 'running');
const done = computed(() => run.value?.processed || 0);
const total = computed(() => run.value?.total || 0);
const percent = computed(() =>
  total.value ? Math.min(100, Math.round((done.value / total.value) * 100)) : 0
);
const cost = computed(() => formatUsd(run.value?.cost_cents, locale.value));
const isShown = computed(
  () => run.value && (isRunning.value || run.value.id !== dismissed.value)
);

const finishedText = computed(() => {
  const item = run.value;
  if (!item || isRunning.value) return '';
  const counts = { done: done.value, total: total.value };
  if (item.cancelled)
    return t('CRM_PENDING_ANALYSIS.PROGRESS.CANCELLED', counts);
  if (item.skip_reason) {
    return t('CRM_PENDING_ANALYSIS.PROGRESS.STOPPED', {
      ...counts,
      reason: skipText(t, item.skip_reason),
    });
  }
  if (item.status === 'error') return t('CRM_PENDING_ANALYSIS.PROGRESS.ERROR');
  return t('CRM_PENDING_ANALYSIS.PROGRESS.DONE', {
    analysed: item.analysed,
    total: total.value,
  });
});

let timer = null;
const stopPolling = () => {
  clearTimeout(timer);
  timer = null;
};

const show = next => {
  const wasRunning = isRunning.value;
  run.value = next || null;
  stopPolling();
  if (isRunning.value) {
    // eslint-disable-next-line no-use-before-define
    timer = setTimeout(load, POLL_MS);
  } else if (wasRunning) {
    emit('finished', run.value);
  }
};

const load = async () => {
  try {
    const { data } = await CrmConversationAnalysesAPI.progress();
    show(data.run);
  } catch (error) {
    // Off for the account, or the network: try again while it ran.
    if (isRunning.value) timer = setTimeout(load, POLL_MS);
  }
};

const cancel = async () => {
  isCancelling.value = true;
  try {
    const { data } = await CrmConversationAnalysesAPI.cancel();
    show(data.run);
  } catch (error) {
    useAlert(requestErrorText(t, error));
  } finally {
    isCancelling.value = false;
  }
};

const dismiss = () => {
  dismissed.value = run.value?.id || 0;
  sessionStorage.setItem(DISMISSED_KEY, String(dismissed.value));
};

onMounted(load);
onBeforeUnmount(stopPolling);

// A run just started in the same screen.
defineExpose({ track: show, refresh: load });
</script>

<template>
  <div
    v-if="isShown"
    data-testid="pending-analysis-progress"
    :data-status="run.status"
    role="status"
    class="flex flex-col min-w-0 gap-2 px-4 py-3 text-sm border rounded-xl border-n-weak bg-n-alpha-1 text-n-slate-12"
  >
    <span v-if="title" class="text-xs break-words text-n-slate-11">
      {{ title }}
    </span>
    <!-- Running, "Cancelar" may drop below the text on a phone; the close X
         stays beside it. -->
    <div
      class="flex items-center justify-between min-w-0 gap-2"
      :class="isRunning ? 'flex-wrap' : 'flex-nowrap'"
    >
      <span class="flex items-start flex-1 min-w-0 gap-2">
        <span
          aria-hidden="true"
          class="mt-0.5 shrink-0 size-4"
          :class="
            isRunning
              ? 'i-lucide-loader-circle animate-spin motion-reduce:animate-none text-n-blue-11'
              : 'i-lucide-sparkles text-n-slate-11'
          "
        />
        <span class="min-w-0 break-words" data-testid="pending-analysis-text">
          {{
            isRunning
              ? t('CRM_PENDING_ANALYSIS.PROGRESS.RUNNING', {
                  done,
                  total,
                })
              : finishedText
          }}
        </span>
      </span>
      <Button
        v-if="isRunning"
        data-testid="pending-analysis-cancel"
        :label="t('CRM_PENDING_ANALYSIS.PROGRESS.CANCEL')"
        variant="faded"
        color="ruby"
        size="sm"
        type="button"
        class="shrink-0"
        :is-loading="isCancelling"
        @click="cancel"
      />
      <Button
        v-else
        data-testid="pending-analysis-dismiss"
        icon="i-lucide-x"
        variant="ghost"
        color="slate"
        size="sm"
        type="button"
        class="shrink-0"
        :aria-label="t('CRM_PENDING_ANALYSIS.PROGRESS.DISMISS')"
        :title="t('CRM_PENDING_ANALYSIS.PROGRESS.DISMISS')"
        @click="dismiss"
      />
    </div>
    <div
      v-if="isRunning"
      class="w-full h-1.5 overflow-hidden rounded-full bg-n-slate-4"
      role="progressbar"
      :aria-valuenow="percent"
      aria-valuemin="0"
      aria-valuemax="100"
      :aria-label="t('CRM_PENDING_ANALYSIS.PROGRESS.LABEL')"
    >
      <div
        class="h-full rounded-full bg-n-blue-9 transition-[width] motion-reduce:transition-none"
        :style="{ width: `${percent}%` }"
      />
    </div>
    <span class="text-xs break-words text-n-slate-11">
      <template v-if="!isRunning && run.failed">
        {{ t('CRM_PENDING_ANALYSIS.PROGRESS.FAILED', { n: run.failed }) }} ·
      </template>
      {{ t('CRM_PENDING_ANALYSIS.PROGRESS.COST', { cost }) }}
    </span>
  </div>
</template>
