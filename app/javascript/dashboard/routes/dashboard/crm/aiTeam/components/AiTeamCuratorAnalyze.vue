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

// "Analisar um período" of the Curador, Auditor e Treinador: a reading apart
// from the daily round, of the last days or of two dates, of one inbox and with
// a maximum if the person wants. It shows how many conversations the period has
// (only the ones that changed since their last reading) and the estimated cost,
// and always asks for a confirmation before it reads. The reading runs in the
// background; this shows how far it got, and why it stopped when it did. Its
// result goes to the suggestions of the Base de conhecimento (and, with Avaliar
// on, the ratings to Uso e auditoria da IA: audits).
const props = defineProps({
  enabled: { type: Boolean, default: false },
});
const emit = defineEmits(['started']);

const CUSTOM = 'custom';
const PERIODS = ['7', '30', '90', CUSTOM];
const POLL_MS = 10000;
// While the person types the maximum or a date, the estimate waits.
const TYPING_MS = 500;

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const inboxes = useMapGetter('inboxes/getInboxes');

const period = ref('30');
const from = ref('');
const to = ref('');
const max = ref('');
const inboxId = ref('');
const data = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
const isStarting = ref(false);
const confirming = ref(false);

const money = cents => formatUsd(cents, locale.value);
// 2951 -> "2.951"
const number = value =>
  Number(value || 0).toLocaleString(locale.value.replace('_', '-'));
const periodLabel = value =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(
    `CRM_AI_TEAM.CURATOR.PERIODS.${value === CUSTOM ? 'CUSTOM' : `DAYS_${value}`}`
  );

const lastRun = computed(() => data.value?.last_run || null);
const running = computed(() => Boolean(data.value?.running));
const count = computed(() => Number(data.value?.count || 0));
const available = computed(() => Number(data.value?.available || 0));
const total = computed(() => available.value || count.value);

// The dates of the person's calendar, as the date fields give them (YYYY-MM-DD).
const pad = value => String(value).padStart(2, '0');
const today = () => {
  const now = new Date();
  return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
};
const isCustom = computed(() => period.value === CUSTOM);
const maxText = computed(() => String(max.value ?? '').trim());

// What is missing or wrong in the fields, as a text ('' when they are fine).
const fieldsProblem = computed(() => {
  if (isCustom.value && !(from.value && to.value))
    return t('CRM_AI_TEAM.CURATOR.PICK_DATES');
  if (isCustom.value && (from.value > to.value || from.value > today()))
    return t('CRM_AI_TEAM.CURATOR.INVALID_PERIOD');
  if (maxText.value && !/^[1-9]\d{0,6}$/.test(maxText.value))
    return t('CRM_AI_TEAM.CURATOR.INVALID_MAX');
  return '';
});
const params = () => ({
  period: period.value,
  from: isCustom.value ? from.value : undefined,
  to: isCustom.value ? to.value : undefined,
  inbox_id: inboxId.value || undefined,
  max: maxText.value ? Number(maxText.value) : undefined,
});

// The running reading may be the daily round, which has no total to show.
const askedIsRunning = computed(() => lastRun.value?.status === 'running');
// The last reading a person asked for, once it ended.
const lastReading = computed(() =>
  lastRun.value && !askedIsRunning.value ? lastRun.value : null
);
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

const isLocked = computed(() => isStarting.value || running.value);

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
  // Nothing to count until the fields are complete.
  if (fieldsProblem.value) {
    isLoading.value = false;
    return;
  }
  if (!quiet) {
    isLoading.value = true;
    hasError.value = false;
  }
  try {
    const { data: payload } = await CrmKnowledgeLearningAPI.estimate(params());
    if (request !== lastLoad) return;
    data.value = payload;
    // While a reading runs, its progress is read again.
    if (payload.running)
      timer = setTimeout(() => load({ quiet: true }), POLL_MS);
  } catch (error) {
    if (request !== lastLoad) return;
    // One failed progress check must not leave the card on "reading" forever.
    if (quiet) timer = setTimeout(() => load({ quiet: true }), POLL_MS);
    else hasError.value = true;
  } finally {
    if (request === lastLoad) isLoading.value = false;
  }
};

let typing = null;
const stopTyping = () => {
  if (typing) clearTimeout(typing);
  typing = null;
};
const changed = wait => {
  stopTyping();
  confirming.value = false;
  // The numbers on the screen are no longer the ones of the fields.
  isLoading.value = !fieldsProblem.value;
  if (wait) typing = setTimeout(load, wait);
  else load();
};
watch([period, inboxId], () => changed(0));
watch([from, to, max], () => changed(TYPING_MS));

const ERRORS = {
  off: 'CRM_AI_TEAM.CURATOR.OFF',
  running: 'CRM_AI_TEAM.CURATOR.RUNNING_ALREADY',
  nothing_new: 'CRM_AI_TEAM.CURATOR.NOTHING_NEW',
  confirmation_required: 'CRM_AI_TEAM.CURATOR.CONFIRM_NEEDED',
  invalid_period: 'CRM_AI_TEAM.CURATOR.INVALID_PERIOD',
  invalid_max: 'CRM_AI_TEAM.CURATOR.INVALID_MAX',
};

const start = async () => {
  if (!canStart.value) return;
  // Always: the person sees the cost before anything is read.
  if (!confirming.value) {
    confirming.value = true;
    return;
  }
  isStarting.value = true;
  try {
    const { data: payload } = await CrmKnowledgeLearningAPI.start({
      ...params(),
      confirmed: true,
      confirmed_cents: data.value.total_cents,
    });
    confirming.value = false;
    useAlert(
      t(
        'CRM_AI_TEAM.CURATOR.STARTED',
        { count: number(payload.queued) },
        payload.queued
      )
    );
    emit('started', payload);
    load({ quiet: true });
  } catch (error) {
    const code = error?.response?.data?.error;
    // With a new cost the question stays open, now with the new amount.
    confirming.value = code === 'confirmation_required';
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
onBeforeUnmount(() => {
  stopPolling();
  stopTyping();
});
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
          class="ltr:pr-6 rtl:pl-6"
          :class="FIELD_CLASS"
          data-testid="ai-team-curator-period"
          :disabled="isLocked"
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
          class="ltr:pr-6 rtl:pl-6"
          :class="FIELD_CLASS"
          data-testid="ai-team-curator-inbox"
          :disabled="isLocked"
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
      <template v-if="isCustom">
        <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
          {{ t('CRM_AI_TEAM.CURATOR.FROM') }}
          <input
            v-model="from"
            type="date"
            :max="to || today()"
            :class="FIELD_CLASS"
            class="!mb-0"
            data-testid="ai-team-curator-from"
            :disabled="isLocked"
          />
        </label>
        <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
          {{ t('CRM_AI_TEAM.CURATOR.TO') }}
          <input
            v-model="to"
            type="date"
            :min="from || undefined"
            :max="today()"
            :class="FIELD_CLASS"
            class="!mb-0"
            data-testid="ai-team-curator-to"
            :disabled="isLocked"
          />
        </label>
      </template>
      <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
        {{ t('CRM_AI_TEAM.CURATOR.MAX') }}
        <input
          v-model="max"
          type="text"
          inputmode="numeric"
          :placeholder="t('CRM_AI_TEAM.CURATOR.MAX_PLACEHOLDER')"
          :class="FIELD_CLASS"
          class="!mb-0"
          data-testid="ai-team-curator-max"
          :disabled="isLocked"
        />
      </label>
    </div>

    <p
      v-if="fieldsProblem"
      role="status"
      class="m-0 text-xs break-words text-n-amber-11"
      data-testid="ai-team-curator-fields"
    >
      {{ fieldsProblem }}
    </p>
    <p
      v-else-if="isLoading"
      role="status"
      class="flex items-center gap-2 m-0 text-sm break-words text-n-slate-11"
      data-testid="ai-team-curator-counting"
    >
      <Spinner :size="14" class="shrink-0" />
      {{ t('CRM_AI_TEAM.CURATOR.COUNTING') }}
    </p>
    <div v-else-if="hasError" class="flex flex-col items-start gap-2">
      <p role="alert" class="m-0 text-sm break-words text-n-ruby-11">
        {{ t('CRM_AI_TEAM.CURATOR.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_TEAM.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load()"
      />
    </div>
    <template v-else-if="data">
      <p
        v-if="running"
        role="status"
        class="flex items-center gap-2 m-0 text-sm break-words text-n-slate-12"
        data-testid="ai-team-curator-running"
      >
        <Spinner :size="14" class="shrink-0" />
        {{
          askedIsRunning
            ? t('CRM_AI_TEAM.CURATOR.PROGRESS', {
                read: number(lastRun.read),
                requested: number(lastRun.requested),
              })
            : t('CRM_AI_TEAM.CURATOR.RUNNING_DAILY')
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
            {{
              t(
                'CRM_AI_TEAM.CURATOR.CONVERSATIONS',
                { count: number(total) },
                total
              )
            }}
            <span
              v-if="total > count"
              class="block text-xs text-n-slate-11"
              data-testid="ai-team-curator-will-read"
            >
              {{
                t(
                  'CRM_AI_TEAM.CURATOR.WILL_READ',
                  { count: number(count) },
                  count
                )
              }}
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
            t(
              'CRM_AI_TEAM.CURATOR.CONFIRM',
              {
                count: number(count),
                amount: money(data.total_cents),
                cap: money(data.cap_cents),
              },
              count
            )
          }}
        </p>
        <p v-if="data.over_budget" class="m-0 break-words">
          {{
            t('CRM_AI_TEAM.CURATOR.CONFIRM_BUDGET', {
              left: money(data.remaining_cents),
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
      <div
        v-if="lastReading"
        class="flex flex-col gap-0.5 text-xs text-n-slate-11"
        data-testid="ai-team-curator-last"
      >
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
      <p class="m-0 text-xs break-words text-n-slate-11">
        {{ t('CRM_AI_TEAM.CURATOR.ONLY_SUGGESTS') }}
      </p>
    </template>
  </section>
</template>
