<script setup>
import { computed, onBeforeUnmount, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { formatUsd } from '../../settings/crmAi/helpers';
import {
  errorText,
  modelLabel,
  optionKey,
  requestErrorText,
  statusLabel,
} from './pendingAnalysis';

// "Analisar com IA" (administrators): which conversations, which AI, how many
// and what it should cost, then a yes. Opened with the conversations picked
// in the list (open({ ids })) or with no ids, to choose inboxes and a period.
// It only queues the work: the AI reads the conversations a few at a time and
// never answers a customer or changes a conversation.
const emit = defineEmits(['started']);

const FIELD =
  'w-full h-9 py-0 px-2 mb-0 text-sm border rounded-lg bg-n-alpha-black2 border-n-weak text-n-slate-12';
const ESTIMATE_WAIT_MS = 400;

const { t, locale } = useI18n();
const dialog = useTemplateRef('dialog');

const ids = ref([]);
const choices = ref(null);
const inboxIds = ref([]);
const since = ref('');
const until = ref('');
const statuses = ref([]);
const again = ref(false);
const chosenKey = ref('');
const estimate = ref(null);
const isLoading = ref(false);
const isEstimating = ref(false);
const isStarting = ref(false);
const loadError = ref('');
const estimateError = ref('');

const bySelection = computed(() => ids.value.length > 0);
const options = computed(() => estimate.value?.options || []);
const chosen = computed(
  () =>
    options.value.find(option => optionKey(option) === chosenKey.value) ||
    options.value[0] ||
    null
);
const queued = computed(() => estimate.value?.queued || 0);
const count = computed(() => estimate.value?.count || 0);
const limit = computed(() => estimate.value?.limit || choices.value?.limit);
const blockedReason = computed(
  () => estimate.value?.blocked_reason || choices.value?.blocked_reason || ''
);
const isRunning = computed(
  () =>
    Boolean(estimate.value?.running) || choices.value?.run?.status === 'running'
);
const usd = cents => formatUsd(cents, locale.value);
// The estimate covers the queued ones (at most the limit).
const cost = computed(() => chosen.value?.total_cents || 0);
const remaining = computed(() => estimate.value?.remaining_cents);
const overRemaining = computed(
  () =>
    remaining.value !== null &&
    remaining.value !== undefined &&
    cost.value > remaining.value
);

const title = computed(() =>
  bySelection.value
    ? t('CRM_PENDING_ANALYSIS.DIALOG.TITLE_SELECTED', { n: ids.value.length })
    : t('CRM_PENDING_ANALYSIS.DIALOG.TITLE')
);
const canStart = computed(
  () =>
    Boolean(chosen.value) &&
    queued.value > 0 &&
    !blockedReason.value &&
    !isRunning.value &&
    !isEstimating.value &&
    !estimateError.value
);

const filters = () =>
  bySelection.value
    ? { ids: ids.value, again: again.value }
    : {
        inboxIds: inboxIds.value,
        since: since.value,
        until: until.value,
        statuses: statuses.value,
        again: again.value,
      };

let lastEstimate = 0;
const loadEstimate = async () => {
  lastEstimate += 1;
  const request = lastEstimate;
  isEstimating.value = true;
  estimateError.value = '';
  try {
    const { data } = await CrmConversationAnalysesAPI.estimate(filters());
    if (request !== lastEstimate) return;
    estimate.value = data;
    if (!data.options?.some(option => optionKey(option) === chosenKey.value)) {
      const preferred = data.options?.find(option => option.default);
      chosenKey.value = optionKey(preferred || data.options?.[0]);
    }
  } catch (error) {
    if (request !== lastEstimate) return;
    estimate.value = null;
    estimateError.value = requestErrorText(t, error);
  } finally {
    if (request === lastEstimate) isEstimating.value = false;
  }
};

let estimateTimer = null;
const estimateSoon = () => {
  clearTimeout(estimateTimer);
  estimateTimer = setTimeout(loadEstimate, ESTIMATE_WAIT_MS);
};
onBeforeUnmount(() => clearTimeout(estimateTimer));

let isOpen = false;
watch([inboxIds, since, until, statuses, again], () => {
  if (isOpen && choices.value) estimateSoon();
});

const open = async ({ ids: picked = [] } = {}) => {
  ids.value = [...picked];
  inboxIds.value = [];
  since.value = '';
  until.value = '';
  again.value = false;
  estimate.value = null;
  loadError.value = '';
  estimateError.value = '';
  choices.value = null;
  isOpen = true;
  dialog.value?.open();
  isLoading.value = true;
  try {
    const { data } = await CrmConversationAnalysesAPI.choices();
    choices.value = data;
    statuses.value = [...(data.statuses || [])];
    await loadEstimate();
  } catch (error) {
    loadError.value = requestErrorText(t, error);
  } finally {
    isLoading.value = false;
  }
};

const onClose = () => {
  isOpen = false;
  clearTimeout(estimateTimer);
};

const toggle = (list, value) =>
  list.includes(value) ? list.filter(item => item !== value) : [...list, value];

const start = async () => {
  if (!canStart.value) return;
  isStarting.value = true;
  try {
    const { data } = await CrmConversationAnalysesAPI.analyzeMany(filters(), {
      provider: chosen.value.provider,
      model: chosen.value.model,
    });
    useAlert(
      t('CRM_PENDING_ANALYSIS.DIALOG.STARTED', { n: data.queued }, data.queued)
    );
    emit('started', data.run);
    dialog.value?.close();
  } catch (error) {
    useAlert(requestErrorText(t, error));
    loadEstimate();
  } finally {
    isStarting.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    :title="title"
    :description="t('CRM_PENDING_ANALYSIS.DIALOG.DESCRIPTION')"
    :confirm-button-label="t('CRM_PENDING_ANALYSIS.DIALOG.CONFIRM')"
    :cancel-button-label="t('CRM_PENDING_ANALYSIS.DIALOG.CANCEL')"
    :disable-confirm-button="!canStart"
    :is-loading="isStarting"
    overflow-y-auto
    @confirm="start"
    @close="onClose"
  >
    <div
      data-testid="pending-analysis-dialog"
      class="flex flex-col min-w-0 gap-4 text-sm text-n-slate-12"
    >
      <div v-if="isLoading" class="flex justify-center py-6">
        <Spinner />
      </div>
      <p
        v-else-if="loadError"
        role="alert"
        data-testid="pending-analysis-load-error"
        class="mb-0 break-words text-n-ruby-11"
      >
        {{ loadError }}
      </p>
      <template v-else-if="choices">
        <p
          v-if="isRunning"
          role="alert"
          data-testid="pending-analysis-running"
          class="mb-0 break-words text-n-amber-11"
        >
          {{ errorText(t, 'running') }}
        </p>
        <template v-if="!bySelection">
          <fieldset class="flex flex-col min-w-0 gap-1.5 p-0 m-0 border-0">
            <legend class="p-0 mb-1.5 text-xs text-n-slate-11">
              {{ t('CRM_PENDING_ANALYSIS.DIALOG.INBOXES') }}
            </legend>
            <div
              class="flex flex-col gap-1.5 overflow-y-auto max-h-40 p-2 rounded-lg border border-n-weak"
            >
              <label
                v-for="inbox in choices.inboxes"
                :key="inbox.id"
                data-testid="pending-analysis-inbox"
                class="flex items-start min-w-0 gap-2 mb-0 cursor-pointer"
              >
                <input
                  type="checkbox"
                  class="mt-0.5 shrink-0"
                  :value="inbox.id"
                  :checked="inboxIds.includes(inbox.id)"
                  @change="inboxIds = toggle(inboxIds, inbox.id)"
                />
                <span class="min-w-0 break-words">{{ inbox.name }}</span>
              </label>
            </div>
            <span class="text-xs text-n-slate-11">
              {{ t('CRM_PENDING_ANALYSIS.DIALOG.INBOXES_HINT') }}
            </span>
          </fieldset>
          <div class="flex flex-wrap min-w-0 gap-3">
            <label
              class="flex flex-col flex-1 min-w-[8rem] gap-1 mb-0 text-xs text-n-slate-11"
            >
              {{ t('CRM_PENDING_ANALYSIS.DIALOG.SINCE') }}
              <input
                v-model="since"
                data-testid="pending-analysis-since"
                type="date"
                :max="until || undefined"
                :class="FIELD"
              />
            </label>
            <label
              class="flex flex-col flex-1 min-w-[8rem] gap-1 mb-0 text-xs text-n-slate-11"
            >
              {{ t('CRM_PENDING_ANALYSIS.DIALOG.UNTIL') }}
              <input
                v-model="until"
                data-testid="pending-analysis-until"
                type="date"
                :min="since || undefined"
                :class="FIELD"
              />
            </label>
          </div>
          <fieldset class="flex flex-col min-w-0 gap-1.5 p-0 m-0 border-0">
            <legend class="p-0 mb-1.5 text-xs text-n-slate-11">
              {{ t('CRM_PENDING_ANALYSIS.DIALOG.STATUSES') }}
            </legend>
            <div class="flex flex-wrap gap-x-4 gap-y-1.5">
              <label
                v-for="status in choices.statuses"
                :key="status"
                :data-testid="`pending-analysis-status-${status}`"
                class="flex items-center gap-2 mb-0 cursor-pointer"
              >
                <input
                  type="checkbox"
                  class="shrink-0"
                  :checked="statuses.includes(status)"
                  @change="statuses = toggle(statuses, status)"
                />
                {{ statusLabel(t, status) }}
              </label>
            </div>
          </fieldset>
        </template>
        <label class="flex items-start min-w-0 gap-2 mb-0 cursor-pointer">
          <input
            v-model="again"
            data-testid="pending-analysis-again"
            type="checkbox"
            class="mt-0.5 shrink-0"
          />
          <span class="flex flex-col min-w-0 gap-0.5">
            <span class="break-words">
              {{ t('CRM_PENDING_ANALYSIS.DIALOG.AGAIN') }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{ t('CRM_PENDING_ANALYSIS.DIALOG.AGAIN_HINT') }}
            </span>
          </span>
        </label>
        <label
          v-if="options.length"
          class="flex flex-col min-w-0 gap-1 mb-0 text-xs text-n-slate-11"
        >
          {{ t('CRM_PENDING_ANALYSIS.DIALOG.MODEL') }}
          <select
            v-model="chosenKey"
            data-testid="pending-analysis-model"
            :class="FIELD"
          >
            <option
              v-for="option in options"
              :key="optionKey(option)"
              :value="optionKey(option)"
            >
              {{
                t('CRM_PENDING_ANALYSIS.DIALOG.MODEL_OPTION', {
                  model: modelLabel(option),
                  cost: usd(option.total_cents),
                })
              }}
            </option>
          </select>
        </label>
        <div
          data-testid="pending-analysis-summary"
          class="flex flex-col min-w-0 gap-1 p-3 rounded-lg bg-n-alpha-2"
          aria-live="polite"
        >
          <span v-if="isEstimating" class="flex items-center gap-2">
            <Spinner :size="16" />
            {{ t('CRM_PENDING_ANALYSIS.DIALOG.ESTIMATING') }}
          </span>
          <span
            v-else-if="estimateError"
            role="alert"
            class="break-words text-n-ruby-11"
          >
            {{ estimateError }}
          </span>
          <template v-else-if="estimate">
            <span
              data-testid="pending-analysis-count"
              class="font-medium break-words"
            >
              {{
                queued
                  ? t(
                      'CRM_PENDING_ANALYSIS.DIALOG.COUNT',
                      { n: queued },
                      queued
                    )
                  : t('CRM_PENDING_ANALYSIS.DIALOG.NONE')
              }}
            </span>
            <span
              v-if="count > queued"
              data-testid="pending-analysis-limit"
              class="text-xs break-words text-n-slate-11"
            >
              {{ t('CRM_PENDING_ANALYSIS.DIALOG.LIMIT', { count, limit }) }}
            </span>
            <span
              v-if="queued && chosen"
              data-testid="pending-analysis-cost"
              class="break-words"
            >
              {{ t('CRM_PENDING_ANALYSIS.DIALOG.COST', { cost: usd(cost) }) }}
            </span>
            <span
              v-if="queued && chosen"
              class="text-xs break-words text-n-slate-11"
            >
              {{ t('CRM_PENDING_ANALYSIS.DIALOG.COST_HINT') }}
            </span>
            <span
              v-if="remaining !== null && remaining !== undefined"
              data-testid="pending-analysis-remaining"
              class="text-xs break-words"
              :class="overRemaining ? 'text-n-amber-11' : 'text-n-slate-11'"
            >
              {{
                overRemaining
                  ? t('CRM_PENDING_ANALYSIS.DIALOG.OVER_REMAINING', {
                      amount: usd(remaining),
                    })
                  : t('CRM_PENDING_ANALYSIS.DIALOG.REMAINING', {
                      amount: usd(remaining),
                    })
              }}
            </span>
            <span
              v-if="!options.length"
              role="alert"
              class="break-words text-n-ruby-11"
            >
              {{ errorText(t, 'no_model') }}
            </span>
            <span
              v-if="blockedReason"
              role="alert"
              data-testid="pending-analysis-blocked"
              class="break-words text-n-ruby-11"
            >
              {{ errorText(t, blockedReason) }}
            </span>
          </template>
        </div>
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('CRM_PENDING_ANALYSIS.NEVER_SENDS') }}
        </p>
      </template>
    </div>
  </Dialog>
</template>
