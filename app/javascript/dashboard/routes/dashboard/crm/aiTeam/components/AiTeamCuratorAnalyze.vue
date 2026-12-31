<script setup>
import { computed, onBeforeUnmount, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useMapGetter } from 'dashboard/composables/store';
import CrmKnowledgeLearningAPI from 'dashboard/api/crmKnowledgeLearning';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { formatUsd } from '../../../settings/crmAi/helpers';
import { FIELD_CLASS } from '../../aiAgents/audit';
import {
  CLOSED_STATUSES,
  errorText,
  optionKey,
  requestErrorText,
} from '../../attendance/pendingAnalysis';
import PendingAnalysisProgress from '../../attendance/PendingAnalysisProgress.vue';
import { useReadingEstimate } from '../composables/useReadingEstimate';
import { apiError, workLabel } from '../helpers';
import AiTeamCuratorPendingOptions from './AiTeamCuratorPendingOptions.vue';
import AiTeamCuratorReadingStatus from './AiTeamCuratorReadingStatus.vue';

// "Analisar período" of the Curador, Auditor e Treinador, the one place to ask
// the AI to read past conversations: to learn, to rate and to look for what is
// left to do (Atendimento > Pendências, where the results are). Apart from the
// daily round, up to the one limit of conversations of the dialog (limit, as the
// form has it now; null: all of them).
//
// All that is chosen is one reading of each conversation, with one cost to confirm
// and one progress (knowledge_learning). What it cannot do in the same call (with
// nothing to learn or rate, or with another AI) goes on by itself when it ends, in
// the same cost. Only looking for what is left is a reading of its own
// (conversation_analyses), with its own progress here.
const props = defineProps({
  // Aprender and Avaliar as saved: the parts a reading can do.
  enabled: { type: Boolean, default: false },
  evaluates: { type: Boolean, default: false },
  // Whether this agent has the Avaliar part.
  canEvaluate: { type: Boolean, default: true },
  limit: { type: Number, default: null },
  limitValid: { type: Boolean, default: true },
});
const emit = defineEmits(['started']);

const CUSTOM = 'custom';
const PERIODS = ['7', '30', '90', 'all', CUSTOM];
const POLL_MS = 10000;
// While the person types the limit or a date, or ticks boxes, the estimate waits.
const TYPING_MS = 500;

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();
const inboxes = useMapGetter('inboxes/getInboxes');
const pendingProgress = useTemplateRef('pendingProgress');

const learn = ref(true);
const evaluate = ref(true);
const pending = ref(!props.enabled && !props.evaluates);
const period = ref('30');
const from = ref('');
const to = ref('');
const someInboxes = ref(false);
const inboxIds = ref([]);
const statuses = ref([...CLOSED_STATUSES]);
const again = ref(false);
const model = ref('');
const isStarting = ref(false);
const confirming = ref(false);

const money = cents => formatUsd(cents, locale.value);
// 2951 -> "2.951"
const number = value =>
  Number(value || 0).toLocaleString(locale.value.replace('_', '-'));
const conversations = count =>
  t('CRM_AI_TEAM.CURATOR.CONVERSATIONS', { count: number(count) }, count);

const PERIOD_LABELS = {
  7: 'CRM_AI_TEAM.CURATOR.PERIODS.DAYS_7',
  30: 'CRM_AI_TEAM.CURATOR.PERIODS.DAYS_30',
  90: 'CRM_AI_TEAM.CURATOR.PERIODS.DAYS_90',
  all: 'CRM_AI_TEAM.CURATOR.PERIODS.ALL',
  custom: 'CRM_AI_TEAM.CURATOR.PERIODS.CUSTOM',
};
// eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
const periodLabel = value => t(PERIOD_LABELS[value]);

// The dates of the person's calendar, as the date fields give them (YYYY-MM-DD).
const pad = value => String(value).padStart(2, '0');
const today = () => {
  const now = new Date();
  return `${now.getFullYear()}-${pad(now.getMonth() + 1)}-${pad(now.getDate())}`;
};
const isCustom = computed(() => period.value === CUSTOM);

const learnOn = computed(() => props.enabled && learn.value);
const evaluateOn = computed(
  () => props.canEvaluate && props.evaluates && evaluate.value
);
const readingOn = computed(() => learnOn.value || evaluateOn.value);
// Only one of the two parts of the reading (undefined: both).
const only = computed(() => {
  if (learnOn.value === evaluateOn.value) return undefined;
  return learnOn.value ? 'learn' : 'evaluate';
});

// What is missing or wrong in the fields, as a text ('' when they are fine).
const fieldsProblem = computed(() => {
  if (!readingOn.value && !pending.value)
    return t('CRM_AI_TEAM.CURATOR.PICK_WORK');
  if (isCustom.value && !(from.value && to.value))
    return t('CRM_AI_TEAM.CURATOR.PICK_DATES');
  if (isCustom.value && (from.value > to.value || from.value > today()))
    return t('CRM_AI_TEAM.CURATOR.INVALID_PERIOD');
  if (someInboxes.value && !inboxIds.value.length)
    return t('CRM_AI_TEAM.CURATOR.PICK_INBOXES');
  if (pending.value && !statuses.value.length)
    return t('CRM_AI_TEAM.CURATOR.PENDING_READING.PICK_STATUS');
  if (!props.limitValid) return t('CRM_AI_TEAM.CURATOR.INVALID_MAX');
  return '';
});

const common = () => ({
  period: period.value,
  from: isCustom.value ? from.value : undefined,
  to: isCustom.value ? to.value : undefined,
  // Blank reads them all; without it the API would use the saved limit.
  max: props.limit ?? '',
});
const [LOOKUP, READING] = ['pending', 'reading'];
// Looks for what is left in the same reading that learns or rates.
const joint = computed(() => readingOn.value && pending.value);
const jointParams = () => {
  // Blank until the first answer brings the choices: then, the default one.
  const [provider, name] = model.value.split('|');
  return {
    pending: true,
    statuses: statuses.value,
    again: again.value,
    provider: provider || undefined,
    model: name,
  };
};
const readingParams = () => ({
  ...common(),
  inbox_ids: someInboxes.value ? inboxIds.value : undefined,
  only: only.value,
  ...(joint.value ? jointParams() : {}),
});
const pendingFilters = () => ({
  ...common(),
  inboxIds: someInboxes.value ? inboxIds.value : [],
  statuses: statuses.value,
  again: again.value,
});

const reading = useReadingEstimate(
  () => CrmKnowledgeLearningAPI.estimate(readingParams()),
  { pollMs: POLL_MS }
);
const lookup = useReadingEstimate(() =>
  CrmConversationAnalysesAPI.estimate(pendingFilters())
);

const models = computed(
  () =>
    (joint.value
      ? reading.data.value?.pending?.options
      : lookup.data.value?.options) || []
);
const chosenModel = computed(
  () =>
    models.value.find(option => optionKey(option) === model.value) ||
    models.value.find(option => option.default) ||
    models.value[0] ||
    null
);
watch(models, () => {
  if (chosenModel.value) model.value = optionKey(chosenModel.value);
});

const noCustomerText = count => {
  if (!count) return '';
  const values = { count: number(count) };
  return only.value === 'evaluate'
    ? t('CRM_AI_TEAM.CURATOR.NO_CUSTOMER_LEFT_OUT', values, count)
    : t('CRM_AI_TEAM.CURATOR.NO_CUSTOMER_ONLY_LEARN', values, count);
};

// What the reading does, all of it in one line.
const work = computed(() =>
  workLabel(t, { only: only.value, pending: joint.value })
);
// One reading pays each conversation once; apart: how many need a call of their own.
const sharedText = apart =>
  apart
    ? t(
        'CRM_AI_TEAM.CURATOR.PENDING_READING.APART',
        { count: number(apart) },
        apart
      )
    : t('CRM_AI_TEAM.CURATOR.PENDING_READING.ONE_READING');
const nothingText = () => {
  if (joint.value) return t('CRM_AI_TEAM.CURATOR.PENDING_READING.NOTHING');
  return only.value === 'evaluate'
    ? t('CRM_AI_TEAM.CURATOR.NOTHING_TO_EVALUATE')
    : t('CRM_AI_TEAM.CURATOR.NOTHING_NEW');
};
// The estimate of a reading: how many of the period it reads (count of total),
// what it costs and why it cannot start, if so.
const readingLine = computed(() => {
  const data = reading.data.value;
  const count = Number(data?.count || 0);
  const line = {
    key: READING,
    label: work.value,
    source: reading,
    count,
    total: Number(data?.available || 0) || count,
    cents: Number(data?.total_cents || 0),
    note: '',
    // The ones the customer never wrote in: no score, so no cost for it.
    extra: noCustomerText(Number(data?.no_customer || 0)),
    problem: '',
  };
  if (line.total > count)
    line.note = t(
      'CRM_AI_TEAM.CURATOR.WILL_READ',
      { count: number(count) },
      count
    );
  if (joint.value && count) line.shared = sharedText(data?.pending?.apart);
  if (data?.running || data?.pending?.running)
    line.problem = t('CRM_AI_TEAM.CURATOR.RUNNING_ALREADY');
  else if (only.value === 'evaluate' && data?.audit_enabled === false)
    line.problem = t('CRM_AI_TEAM.CURATOR.EVALUATE_OFF');
  else if (data && !count) line.problem = nothingText();
  else if (joint.value && data && !models.value.length)
    line.problem = errorText(t, 'no_model');
  return line;
});
const pendingLine = computed(() => {
  const data = lookup.data.value;
  const count = Number(data?.queued || 0);
  const line = {
    key: LOOKUP,
    label: t('CRM_AI_TEAM.CURATOR.PENDING_READING.TITLE'),
    source: lookup,
    count,
    total: Number(data?.count || 0),
    cents: Number(chosenModel.value?.total_cents || 0),
    note: '',
    problem: '',
  };
  // Above the limit of Geral, or above what one run takes.
  if (line.total > count)
    line.note =
      count === props.limit
        ? t('CRM_AI_TEAM.CURATOR.WILL_READ', { count: number(count) }, count)
        : t('CRM_AI_TEAM.CURATOR.PENDING_READING.MAX', {
            count: number(count),
          });
  if (data?.running) line.problem = errorText(t, 'running');
  else if (data && !count)
    line.problem = t('CRM_AI_TEAM.CURATOR.PENDING_READING.NOTHING');
  else if (data && !chosenModel.value) line.problem = errorText(t, 'no_model');
  return line;
});
// The one that "Analisar" would start (null: nothing is checked).
const line = computed(() => {
  if (readingOn.value) return readingLine.value;
  return pending.value ? pendingLine.value : null;
});
const isLoading = computed(() => Boolean(line.value?.source.isLoading.value));
const hasFailed = computed(() => Boolean(line.value?.source.error.value));
const estimate = computed(() => line.value?.source.data.value || null);
// It has something to read, and nothing holds it.
const isReady = computed(() => Boolean(estimate.value) && !line.value.problem);

const readingRuns = computed(() => Boolean(reading.data.value?.running));

// Why the AI of the account cannot be used now, as a text ('' when it can).
const BLOCKED = {
  over_budget: 'CRM_AI_TEAM.CURATOR.BLOCKED.BUDGET',
  disabled: 'CRM_AI_TEAM.CURATOR.BLOCKED.DISABLED',
  provider_missing: 'CRM_AI_TEAM.CURATOR.BLOCKED.PROVIDER',
};
const blocked = computed(() => {
  const code = estimate.value?.blocked_reason;
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return code ? t(BLOCKED[code] || 'CRM_AI_TEAM.CURATOR.BLOCKED.OTHER') : '';
});
const remaining = computed(() => {
  const left = estimate.value?.remaining_cents;
  return typeof left === 'number' ? left : null;
});
const overBudget = computed(
  () => remaining.value !== null && line.value.cents > remaining.value
);

const canStart = computed(
  () =>
    !fieldsProblem.value &&
    !isLoading.value &&
    !hasFailed.value &&
    !blocked.value &&
    isReady.value &&
    !isStarting.value
);

let typing = null;
// The reading is asked for even when it is not chosen: it tells what runs now
// and how the last one ended.
const loadReading = options => reading.load(options);
const asksLookup = () => pending.value && !joint.value;
const loadLookup = options =>
  asksLookup() ? lookup.load(options) : lookup.stop();
// The analysis of what is left ended: another one can start.
const reload = () => {
  if (fieldsProblem.value || typing) return;
  loadReading({ quiet: true });
  loadLookup();
};

const stopTyping = () => {
  if (typing) clearTimeout(typing);
  typing = null;
};
// The fields changed: the numbers on the screen are no longer theirs. which:
// the readings to count again; a change while others wait counts them all.
let waiting = new Set();
const LOADERS = { [READING]: loadReading, [LOOKUP]: loadLookup };
const changed = (which, wait = 0) => {
  stopTyping();
  confirming.value = false;
  which.forEach(name => waiting.add(name));
  if (fieldsProblem.value) {
    reading.stop();
    lookup.stop();
    return;
  }
  if (waiting.has(READING)) reading.wait();
  if (waiting.has(LOOKUP) && asksLookup()) lookup.wait();
  const run = () => {
    const names = [...waiting];
    waiting = new Set();
    names.forEach(name => LOADERS[name]());
  };
  if (wait) typing = setTimeout(run, wait);
  else run();
};
const BOTH = [READING, LOOKUP];
watch([period, someInboxes], () => changed(BOTH));
watch([from, to, inboxIds, () => props.limit, () => props.limitValid], () =>
  changed(BOTH, TYPING_MS)
);
watch([learnOn, evaluateOn], () => changed(BOTH));
watch(pending, () => changed(readingOn.value ? BOTH : [LOOKUP]));
// What only the search for what is left asks: it changes the reading that does it.
const searchChanged = wait => changed([joint.value ? READING : LOOKUP], wait);
watch([statuses, again], () => searchChanged(TYPING_MS));
const pickModel = value => {
  model.value = value;
  if (joint.value) searchChanged();
  else confirming.value = false;
};
// A reading that ends (or starts) meanwhile changes what the yes would start:
// the person has to ask again.
watch(isReady, () => {
  if (!isStarting.value) confirming.value = false;
});
// What the reading left to a call of its own started when it ended.
watch(readingRuns, runs => {
  if (!runs) pendingProgress.value?.refresh();
});

const ERRORS = {
  off: 'CRM_AI_TEAM.CURATOR.OFF',
  audit_off: 'CRM_AI_TEAM.CURATOR.EVALUATE_OFF',
  running: 'CRM_AI_TEAM.CURATOR.RUNNING_ALREADY',
  nothing_new: 'CRM_AI_TEAM.CURATOR.NOTHING_NEW',
  confirmation_required: 'CRM_AI_TEAM.CURATOR.CONFIRM_NEEDED',
  invalid_period: 'CRM_AI_TEAM.CURATOR.INVALID_PERIOD',
  invalid_max: 'CRM_AI_TEAM.CURATOR.INVALID_MAX',
};

// How many conversations started to be read (null: the API refused it).
const startReading = async () => {
  try {
    const { data } = await CrmKnowledgeLearningAPI.start({
      ...readingParams(),
      confirmed: true,
      confirmed_cents: estimate.value.total_cents,
    });
    emit('started', data);
    loadReading({ quiet: true });
    // With nothing to learn or rate, only the search for what is left started.
    if (joint.value) pendingProgress.value?.refresh();
    return data.queued;
  } catch (error) {
    const code = error?.response?.data?.error;
    // With a new cost the question stays open, now with the new amount.
    confirming.value = code === 'confirmation_required';
    const text = ERRORS[code]
      ? // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
        t(ERRORS[code])
      : apiError(error, t('CRM_AI_TEAM.GENERIC_ERROR'));
    useAlert(code === 'no_model' ? errorText(t, code) : text);
    if (error?.response?.data?.count !== undefined) {
      reading.data.value = error.response.data;
    }
    return null;
  }
};
const startLookup = async () => {
  const { provider, model: name } = chosenModel.value;
  try {
    const { data } = await CrmConversationAnalysesAPI.analyzeMany(
      pendingFilters(),
      { provider, model: name }
    );
    pendingProgress.value?.track(data.run);
    loadLookup({ quiet: true });
    return data.queued;
  } catch (error) {
    useAlert(requestErrorText(t, error));
    loadLookup();
    return null;
  }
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
    const queued = await (line.value.key === READING
      ? startReading()
      : startLookup());
    if (queued === null) return;
    confirming.value = false;
    useAlert(
      t('CRM_AI_TEAM.CURATOR.STARTED', { count: number(queued) }, queued)
    );
  } finally {
    isStarting.value = false;
  }
};

const suggestionsRoute = computed(() =>
  accountScopedRoute('crm_ai_knowledge', {}, { aba: 'aprovar' })
);
const pendingRoute = computed(() => ({
  ...accountScopedRoute('crm_attendance'),
  query: { tab: 'pending' },
}));

if (!fieldsProblem.value) {
  loadReading();
  loadLookup();
}
onBeforeUnmount(stopTyping);
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-4"
    data-testid="ai-team-curator-analyze"
  >
    <p class="m-0 text-sm break-words text-n-slate-11">
      {{ t('CRM_AI_TEAM.CURATOR.ANALYZE_HELP') }}
    </p>
    <fieldset
      class="flex flex-col min-w-0 gap-2 p-0 m-0 border-0"
      :disabled="isStarting"
    >
      <legend class="p-0 mb-1 text-sm font-medium text-n-slate-12">
        {{ t('CRM_AI_TEAM.CURATOR.WORK') }}
      </legend>
      <label
        class="flex items-start min-w-0 gap-2 mb-0 text-sm cursor-pointer text-n-slate-12"
      >
        <input
          v-model="pending"
          type="checkbox"
          class="mt-0.5 mb-0 mx-0 shrink-0"
          data-testid="ai-team-curator-do-pending"
        />
        <span class="min-w-0 break-words">
          {{ t('CRM_AI_TEAM.CURATOR.PENDING_READING.TITLE') }}
          <span class="block text-xs text-n-slate-11">
            {{ t('CRM_AI_TEAM.CURATOR.PENDING_READING.HELP') }}
          </span>
        </span>
      </label>
      <label
        class="flex items-start min-w-0 gap-2 mb-0 text-sm text-n-slate-12"
        :class="enabled ? 'cursor-pointer' : 'cursor-not-allowed'"
      >
        <input
          type="checkbox"
          class="mt-0.5 mb-0 mx-0 shrink-0"
          data-testid="ai-team-curator-do-learn"
          :checked="learnOn"
          :disabled="!enabled"
          @change="learn = $event.target.checked"
        />
        <span class="min-w-0 break-words">
          {{ t('CRM_AI_TEAM.CURATOR.LEARN') }}
          <span
            class="block text-xs"
            :class="enabled ? 'text-n-slate-11' : 'text-n-amber-11'"
          >
            {{
              enabled
                ? t('CRM_AI_TEAM.CURATOR.LEARN_SHORT')
                : t('CRM_AI_TEAM.CURATOR.OFF')
            }}
          </span>
        </span>
      </label>
      <label
        v-if="canEvaluate"
        class="flex items-start min-w-0 gap-2 mb-0 text-sm text-n-slate-12"
        :class="evaluates ? 'cursor-pointer' : 'cursor-not-allowed'"
      >
        <input
          type="checkbox"
          class="mt-0.5 mb-0 mx-0 shrink-0"
          data-testid="ai-team-curator-do-evaluate"
          :checked="evaluateOn"
          :disabled="!evaluates"
          @change="evaluate = $event.target.checked"
        />
        <span class="min-w-0 break-words">
          {{ t('CRM_AI_TEAM.CURATOR.EVALUATE') }}
          <span
            class="block text-xs"
            :class="evaluates ? 'text-n-slate-11' : 'text-n-amber-11'"
          >
            {{
              evaluates
                ? t('CRM_AI_TEAM.CURATOR.EVALUATE_SHORT')
                : t('CRM_AI_TEAM.CURATOR.EVALUATE_OFF')
            }}
          </span>
        </span>
      </label>
    </fieldset>

    <div class="grid grid-cols-1 gap-3 xs:grid-cols-2">
      <label class="flex flex-col min-w-0 gap-1 text-xs text-n-slate-11">
        {{ t('CRM_AI_TEAM.CURATOR.PERIOD') }}
        <select
          v-model="period"
          class="ltr:pr-6 rtl:pl-6"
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
          v-model="someInboxes"
          class="ltr:pr-6 rtl:pl-6"
          :class="FIELD_CLASS"
          data-testid="ai-team-curator-inbox"
          :disabled="isStarting"
        >
          <option :value="false">
            {{ t('CRM_AI_TEAM.CURATOR.ALL_INBOXES') }}
          </option>
          <option :value="true">
            {{ t('CRM_AI_TEAM.CURATOR.SOME_INBOXES') }}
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
            class="!mb-0 dark:[color-scheme:dark]"
            data-testid="ai-team-curator-from"
            :disabled="isStarting"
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
            class="!mb-0 dark:[color-scheme:dark]"
            data-testid="ai-team-curator-to"
            :disabled="isStarting"
          />
        </label>
      </template>
      <fieldset
        v-if="someInboxes"
        class="flex flex-col min-w-0 gap-2 p-2 m-0 overflow-y-auto border rounded-lg xs:col-span-2 max-h-40 border-n-weak"
        :aria-label="t('CRM_AI_TEAM.CURATOR.INBOX')"
        data-testid="ai-team-curator-inboxes"
        :disabled="isStarting"
      >
        <label
          v-for="inbox in inboxes"
          :key="inbox.id"
          class="flex items-start min-w-0 gap-2 mb-0 text-sm cursor-pointer text-n-slate-12"
        >
          <input
            v-model="inboxIds"
            type="checkbox"
            class="mt-0.5 mb-0 mx-0 shrink-0"
            :value="inbox.id"
          />
          <span class="min-w-0 break-words">{{ inbox.name }}</span>
        </label>
      </fieldset>
    </div>

    <AiTeamCuratorPendingOptions
      v-if="pending"
      v-model:statuses="statuses"
      v-model:again="again"
      :model="model"
      :options="models"
      :disabled="isStarting"
      @update:model="pickModel"
    />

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
    <div v-else-if="hasFailed" class="flex flex-col items-start gap-2">
      <p role="alert" class="m-0 text-sm break-words text-n-ruby-11">
        {{ t('CRM_AI_TEAM.CURATOR.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_TEAM.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="line.source.load()"
      />
    </div>
    <template v-else-if="estimate">
      <div
        class="flex flex-col min-w-0 gap-2 p-3 rounded-lg bg-n-alpha-2"
        data-testid="ai-team-curator-estimate"
      >
        <div
          class="flex flex-wrap items-baseline justify-between min-w-0 gap-x-3 text-sm"
          :data-testid="`ai-team-curator-line-${line.key}`"
        >
          <span class="font-medium break-words text-n-slate-12">
            {{ line.label }}
          </span>
          <span
            v-if="!line.problem"
            class="break-words text-n-slate-12 tabular-nums"
          >
            {{
              t('CRM_AI_TEAM.CURATOR.LINE_COST', {
                conversations: conversations(line.count),
                amount: money(line.cents),
              })
            }}
          </span>
          <span
            v-if="line.problem || line.note"
            class="text-xs break-words basis-full"
            :class="line.problem ? 'text-n-amber-11' : 'text-n-slate-11'"
          >
            {{ line.problem || line.note }}
          </span>
          <span
            v-if="line.extra"
            class="text-xs break-words basis-full text-n-slate-11"
            data-testid="ai-team-curator-no-customer"
          >
            {{ line.extra }}
          </span>
          <span
            v-if="line.shared"
            class="text-xs break-words basis-full text-n-slate-11"
            data-testid="ai-team-curator-shared"
          >
            {{ line.shared }}
          </span>
        </div>
      </div>
      <p
        v-if="blocked"
        role="status"
        class="m-0 text-xs break-words text-n-amber-11"
        data-testid="ai-team-curator-reason"
      >
        {{ blocked }}
      </p>
      <div
        v-if="confirming"
        role="alert"
        class="flex flex-col gap-2 p-3 text-sm rounded-lg bg-n-amber-2 text-n-amber-11"
        data-testid="ai-team-curator-confirm"
      >
        <p class="m-0 break-words">
          {{ t('CRM_AI_TEAM.CURATOR.CONFIRM', { amount: money(line.cents) }) }}
        </p>
        <p class="m-0 break-words">
          {{
            line.key === READING
              ? t('CRM_AI_TEAM.CURATOR.CONFIRM_READING', {
                  work: line.label,
                  conversations: conversations(line.count),
                  cap: money(estimate.cap_cents),
                })
              : t('CRM_AI_TEAM.CURATOR.CONFIRM_PENDING', {
                  work: line.label,
                  conversations: conversations(line.count),
                })
          }}
        </p>
        <p v-if="overBudget" class="m-0 break-words">
          {{
            t('CRM_AI_TEAM.CURATOR.CONFIRM_BUDGET', { left: money(remaining) })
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
      <Button
        v-else
        size="sm"
        type="button"
        icon="i-lucide-sparkles"
        class="self-start max-w-full"
        :label="t('CRM_AI_TEAM.CURATOR.START')"
        :disabled="!canStart"
        :is-loading="isStarting"
        data-testid="ai-team-curator-start"
        @click="start"
      />
    </template>

    <PendingAnalysisProgress
      ref="pendingProgress"
      :title="t('CRM_AI_TEAM.CURATOR.PENDING_READING.TITLE')"
      @finished="reload"
    />
    <AiTeamCuratorReadingStatus
      :running="readingRuns"
      :last-run="reading.data.value?.last_run || null"
      @cancelled="loadReading({ quiet: true })"
    />
    <div class="flex flex-wrap gap-x-4 gap-y-1 text-sm">
      <router-link
        :to="pendingRoute"
        class="break-words text-n-blue-11 hover:underline"
        data-testid="ai-team-curator-see-pending"
      >
        {{ t('CRM_AI_TEAM.CURATOR.PENDING_READING.SEE') }}
      </router-link>
      <router-link
        :to="suggestionsRoute"
        class="break-words text-n-blue-11 hover:underline"
        data-testid="ai-team-curator-see-suggestions"
      >
        {{ t('CRM_AI_TEAM.CURATOR.SEE_SUGGESTIONS') }}
      </router-link>
    </div>
    <div class="flex flex-col gap-1 text-xs text-n-slate-11">
      <p v-if="pending" class="m-0 break-words">
        {{ t('CRM_PENDING_ANALYSIS.NEVER_SENDS') }}
      </p>
      <p v-if="readingOn" class="m-0 break-words">
        {{ t('CRM_AI_TEAM.CURATOR.ONLY_SUGGESTS') }}
      </p>
    </div>
  </section>
</template>
