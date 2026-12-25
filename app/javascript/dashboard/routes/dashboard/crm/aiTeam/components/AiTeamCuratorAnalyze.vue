<script setup>
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import CrmKnowledgeLearningAPI from 'dashboard/api/crmKnowledgeLearning';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { formatUsd } from '../../../settings/crmAi/helpers';
import { FIELD_CLASS } from '../../aiAgents/audit';
import { apiError } from '../helpers';

// "Analisar conversas" of the Curador e Auditor: the period and
// the inbox, how many conversations it would read (only the ones that changed
// since its last reading) and the estimated cost. Above the amount of the
// account (or above what is left of the monthly limit) it asks for a
// confirmation first. The reading runs in the background; this shows how far
// it got and the result goes to the suggestions of the Base de conhecimento
// (and, with Avaliar on, the ratings to Uso e auditoria da IA: audits).
const props = defineProps({
  enabled: { type: Boolean, default: false },
});
const emit = defineEmits(['started']);

const PERIODS = ['7', '30', '90', '365', 'all'];
const POLL_MS = 10000;

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const inboxes = useMapGetter('inboxes/getInboxes');

const period = ref('7');
const inboxId = ref('');
const data = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
const isStarting = ref(false);
const confirming = ref(false);

const money = cents => formatUsd(cents, locale.value);
const periodLabel = value =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_TEAM.CURATOR.PERIODS.${value === 'all' ? 'ALL' : `DAYS_${value}`}`);

const lastRun = computed(() => data.value?.last_run || null);
const running = computed(() => Boolean(data.value?.running));
const count = computed(() => Number(data.value?.count || 0));
const available = computed(() => Number(data.value?.available || 0));

// Why a reading cannot start now, as a text ('' when it can).
const BLOCKED = {
  over_budget: 'CRM_AI_TEAM.CURATOR.BLOCKED.BUDGET',
  disabled: 'CRM_AI_TEAM.CURATOR.BLOCKED.DISABLED',
  provider_missing: 'CRM_AI_TEAM.CURATOR.BLOCKED.PROVIDER',
};
const blockedText = reason =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(BLOCKED[reason] || 'CRM_AI_TEAM.CURATOR.BLOCKED.OTHER');
const reason = computed(() => {
  if (!data.value) return '';
  if (!props.enabled) return t('CRM_AI_TEAM.CURATOR.OFF');
  if (running.value) return '';
  if (data.value.blocked_reason) return blockedText(data.value.blocked_reason);
  if (data.value.queue_full) return t('CRM_AI_TEAM.CURATOR.QUEUE_FULL');
  if (!count.value) return t('CRM_AI_TEAM.CURATOR.NOTHING_NEW');
  return '';
});
const canStart = computed(
  () =>
    Boolean(data.value) &&
    !reason.value &&
    !running.value &&
    !isStarting.value &&
    !isLoading.value
);

let timer = null;
const stopPolling = () => {
  if (timer) clearTimeout(timer);
  timer = null;
};

let lastLoad = 0;
const load = async ({ quiet = false } = {}) => {
  lastLoad += 1;
  const request = lastLoad;
  stopPolling();
  if (!quiet) {
    isLoading.value = true;
    hasError.value = false;
  }
  try {
    const { data: payload } = await CrmKnowledgeLearningAPI.estimate({
      period: period.value,
      inbox_id: inboxId.value || undefined,
    });
    if (request !== lastLoad) return;
    data.value = payload;
    // While a reading runs, its progress is read again.
    if (payload.running)
      timer = setTimeout(() => load({ quiet: true }), POLL_MS);
  } catch (error) {
    if (request === lastLoad && !quiet) hasError.value = true;
  } finally {
    if (request === lastLoad) isLoading.value = false;
  }
};

watch([period, inboxId], () => {
  confirming.value = false;
  load();
});

const ERRORS = {
  off: 'CRM_AI_TEAM.CURATOR.OFF',
  running: 'CRM_AI_TEAM.CURATOR.RUNNING_ALREADY',
  nothing_new: 'CRM_AI_TEAM.CURATOR.NOTHING_NEW',
  queue_full: 'CRM_AI_TEAM.CURATOR.QUEUE_FULL',
  confirmation_required: 'CRM_AI_TEAM.CURATOR.CONFIRM_NEEDED',
};

const start = async () => {
  if (!canStart.value) return;
  if (data.value.needs_confirmation && !confirming.value) {
    confirming.value = true;
    return;
  }
  isStarting.value = true;
  try {
    const { data: payload } = await CrmKnowledgeLearningAPI.start({
      period: period.value,
      inbox_id: inboxId.value || undefined,
      confirmed: confirming.value || undefined,
    });
    confirming.value = false;
    useAlert(
      t(
        'CRM_AI_TEAM.CURATOR.STARTED',
        { count: payload.queued },
        payload.queued
      )
    );
    emit('started', payload);
    load({ quiet: true });
  } catch (error) {
    const code = error?.response?.data?.error;
    if (code === 'confirmation_required') confirming.value = true;
    useAlert(
      ERRORS[code]
        ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
          t(ERRORS[code])
        : apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR'))
    );
    if (error?.response?.data?.count !== undefined) {
      data.value = error.response.data;
    }
  } finally {
    isStarting.value = false;
  }
};

const suggestionsRoute = computed(() => accountScopedRoute('crm_ai_knowledge'));

load();
onBeforeUnmount(stopPolling);
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-3"
    data-testid="ai-team-curator-analyze"
  >
    <div class="flex flex-col gap-0.5">
      <h4 class="m-0 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_TEAM.CURATOR.ANALYZE') }}
      </h4>
      <p class="m-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_AI_TEAM.CURATOR.ANALYZE_HELP') }}
      </p>
    </div>
    <div class="grid grid-cols-1 gap-3 xs:grid-cols-2">
      <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
        {{ t('CRM_AI_TEAM.CURATOR.PERIOD') }}
        <select
          v-model="period"
          :class="FIELD_CLASS"
          data-testid="ai-team-curator-period"
          :disabled="isStarting"
        >
          <option v-for="value in PERIODS" :key="value" :value="value">
            {{ periodLabel(value) }}
          </option>
        </select>
      </label>
      <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
        {{ t('CRM_AI_TEAM.CURATOR.INBOX') }}
        <select
          v-model="inboxId"
          :class="FIELD_CLASS"
          data-testid="ai-team-curator-inbox"
          :disabled="isStarting"
        >
          <option value="">{{ t('CRM_AI_TEAM.CURATOR.ALL_INBOXES') }}</option>
          <option
            v-for="inbox in inboxes"
            :key="inbox.id"
            :value="String(inbox.id)"
          >
            {{ inbox.name }}
          </option>
        </select>
      </label>
    </div>

    <div v-if="isLoading && !data" class="flex justify-center py-3">
      <Spinner />
    </div>
    <div v-else-if="hasError" class="flex flex-col items-start gap-2">
      <p role="alert" class="m-0 text-sm break-words text-n-ruby-11">
        {{ t('CRM_AI_TEAM.CURATOR.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_TEAM.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <template v-else-if="data">
      <p
        v-if="running && lastRun"
        role="status"
        class="flex items-center gap-2 m-0 text-sm break-words text-n-slate-12"
        data-testid="ai-team-curator-running"
      >
        <Spinner :size="14" class="shrink-0" />
        {{
          t('CRM_AI_TEAM.CURATOR.PROGRESS', {
            read: lastRun.read || 0,
            requested: lastRun.requested || 0,
          })
        }}
      </p>
      <dl
        v-else
        class="grid grid-cols-1 gap-x-4 gap-y-1 m-0 text-sm xs:grid-cols-2"
        data-testid="ai-team-curator-estimate"
      >
        <div class="flex flex-col min-w-0">
          <dt class="text-xs text-n-slate-11">
            {{ t('CRM_AI_TEAM.CURATOR.TO_READ') }}
          </dt>
          <dd class="m-0 break-words text-n-slate-12">
            {{ t('CRM_AI_TEAM.CURATOR.CONVERSATIONS', { count }, count) }}
            <span
              v-if="available > count"
              class="block text-xs text-n-slate-11"
            >
              {{ t('CRM_AI_TEAM.CURATOR.MORE', { count: available - count }) }}
            </span>
          </dd>
        </div>
        <div class="flex flex-col min-w-0">
          <dt class="text-xs text-n-slate-11">
            {{ t('CRM_AI_TEAM.CURATOR.COST') }}
          </dt>
          <dd
            class="m-0 break-words text-n-slate-12"
            data-testid="ai-team-curator-cost"
          >
            {{ money(data.total_cents) }}
            <span class="block text-xs text-n-slate-11">
              {{
                t('CRM_AI_TEAM.CURATOR.PER_CONVERSATION', {
                  amount: money(data.per_conversation_cents),
                })
              }}
            </span>
          </dd>
        </div>
      </dl>
      <p
        v-if="data.audits"
        class="m-0 text-xs break-words text-n-slate-11"
        data-testid="ai-team-curator-audits"
      >
        {{ t('CRM_AI_TEAM.CURATOR.AUDITS_INCLUDED') }}
      </p>
      <p
        v-if="reason"
        role="status"
        class="m-0 text-xs break-words text-n-amber-11"
        data-testid="ai-team-curator-reason"
      >
        {{ reason }}
      </p>
      <div
        v-if="confirming"
        role="alert"
        class="flex flex-col gap-2 p-3 text-sm rounded-lg bg-n-amber-2 text-n-amber-11"
        data-testid="ai-team-curator-confirm"
      >
        <p class="m-0 break-words">
          {{
            data.over_budget
              ? t('CRM_AI_TEAM.CURATOR.CONFIRM_BUDGET', {
                  amount: money(data.total_cents),
                  left: money(data.remaining_cents),
                })
              : t('CRM_AI_TEAM.CURATOR.CONFIRM', {
                  amount: money(data.total_cents),
                  limit: money(data.confirm_cents),
                })
          }}
        </p>
        <div class="flex flex-wrap gap-2">
          <Button
            size="sm"
            type="button"
            :label="t('CRM_AI_TEAM.CURATOR.CONFIRM_START')"
            :is-loading="isStarting"
            data-testid="ai-team-curator-confirm-start"
            @click="start"
          />
          <Button
            size="sm"
            variant="faded"
            color="slate"
            type="button"
            :label="t('CRM_AI_TEAM.CURATOR.CONFIRM_BACK')"
            @click="confirming = false"
          />
        </div>
      </div>
      <div v-else class="flex flex-wrap items-center gap-2">
        <Button
          size="sm"
          type="button"
          icon="i-lucide-book-open-check"
          class="max-w-full"
          :label="t('CRM_AI_TEAM.CURATOR.ANALYZE')"
          :disabled="!canStart"
          :is-loading="isStarting"
          data-testid="ai-team-curator-start"
          @click="start"
        />
        <router-link
          :to="suggestionsRoute"
          class="text-sm break-words text-n-blue-11 hover:underline"
        >
          {{ t('CRM_AI_TEAM.CURATOR.SEE_SUGGESTIONS') }}
        </router-link>
      </div>
      <p class="m-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_AI_TEAM.CURATOR.ONLY_SUGGESTS') }}
      </p>
    </template>
  </section>
</template>
