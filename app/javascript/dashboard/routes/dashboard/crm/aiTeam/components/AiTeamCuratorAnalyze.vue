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
  errorText,
  optionKey,
  requestErrorText,
} from '../../attendance/pendingAnalysis';
import PendingAnalysisProgress from '../../attendance/PendingAnalysisProgress.vue';
import { useReadingEstimate } from '../composables/useReadingEstimate';
import { apiError } from '../helpers';
import AiTeamCuratorPendingOptions from './AiTeamCuratorPendingOptions.vue';
import AiTeamCuratorReadingStatus from './AiTeamCuratorReadingStatus.vue';

// "Analisar período" of the Curador, Auditor e Treinador, the one place to ask
// the AI to read past conversations: to learn, to rate and to look for what is
// left to do (Atendimento > Pendências, where the results are). Apart from the
// daily round, up to the one limit of conversations of the dialog (limit, as the
// form has it now; null: all of them).
//
// Learning and rating are one reading of each conversation (knowledge_learning).
// Looking for what is left is another one, of other conversations and with its
// own AI (conversation_analyses): with both chosen, the cost shown is the sum of
// the two, and the person confirms it once. Each reading runs in the background,
// with its own progress here; one that is running does not hold the other.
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
const statuses = ref(['open', 'pending', 'snoozed']);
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
const readingParams = () => ({
  ...common(),
  inbox_ids: someInboxes.value ? inboxIds.value : undefined,
  only: only.value,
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

const models = computed(() => lookup.data.value?.options || []);
const chosenModel = computed(
  () =>
    models.value.find(option => optionKey(option) === model.value) ||
    models.value.find(option => option.default) ||
    models.value[0] ||
    null
);
watch(models, () => {
  model.value = optionKey(chosenModel.value);
});

const noCustomerText = count => {
  if (!count) return '';
  const values = { count: number(count) };
  return only.value === 'evaluate'
    ? t('CRM_AI_TEAM.CURATOR.NO_CUSTOMER_LEFT_OUT', values, count)
    : t('CRM_AI_TEAM.CURATOR.NO_CUSTOMER_ONLY_LEARN', values, count);
};

// One line of the estimate for each reading chosen: how many of the period it
// reads (count of total), what it costs and why it cannot start, if so.
const readingLine = computed(() => {
  const data = reading.data.value;
  const count = Number(data?.count || 0);
  const line = {
    key: 'reading',
    label: t('CRM_AI_TEAM.CURATOR.LEARN_AND_EVALUATE'),
    source: reading,
    count,
    total: Number(data?.available || 0) || count,
    cents: Number(data?.total_cents || 0),
    note: '',
    // The ones the customer never wrote in: no score, so no cost for it.
    extra: noCustomerText(Number(data?.no_customer || 0)),
    problem: '',
  };
  if (only.value === 'learn') line.label = t('CRM_AI_TEAM.CURATOR.LEARN');
  if (only.value === 'evaluate') line.label = t('CRM_AI_TEAM.CURATOR.EVALUATE');
  if (line.total > count)
    line.note = t(
      'CRM_AI_TEAM.CURATOR.WILL_READ',
      { count: number(count) },
      count
    );
  if (data?.running) line.problem = t('CRM_AI_TEAM.CURATOR.RUNNING_ALREADY');
  else if (only.value === 'evaluate' && data?.audit_enabled === false)
    line.problem = t('CRM_AI_TEAM.CURATOR.EVALUATE_OFF');
  else if (data && !count)
    line.problem =
      only.value === 'evaluate'
        ? t('CRM_AI_TEAM.CURATOR.NOTHING_TO_EVALUATE')
        : t('CRM_AI_TEAM.CURATOR.NOTHING_NEW');
  return line;
});
const pendingLine = computed(() => {
  const data = lookup.data.value;
  const count = Number(data?.queued || 0);
  const line = {
    key: 'pending',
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
const lines = computed(() => [
  ...(readingOn.value ? [readingLine.value] : []),
  ...(pending.value ? [pendingLine.value] : []),
]);
const isLoading = computed(() =>
  lines.value.some(line => line.source.isLoading.value)
);
const failedLines = computed(() =>
  lines.value.filter(line => line.source.error.value)
);
const isCounted = computed(
  () =>
    lines.value.length > 0 && lines.value.every(line => line.source.data.value)
);
// What "Analisar" starts: the others have nothing to read or are running.
const toStart = computed(() =>
  isCounted.value ? lines.value.filter(line => !line.problem) : []
);
const totalCents = computed(() =>
  toStart.value.reduce((sum, line) => sum + line.cents, 0)
);

const readingRuns = computed(() => Boolean(reading.data.value?.running));

// Why the AI of the account cannot be used now, as a text ('' when it can).
const BLOCKED = {
  over_budget: 'CRM_AI_TEAM.CURATOR.BLOCKED.BUDGET',
  disabled: 'CRM_AI_TEAM.CURATOR.BLOCKED.DISABLED',
  provider_missing: 'CRM_AI_TEAM.CURATOR.BLOCKED.PROVIDER',
};
const blocked = computed(() => {
  const line = lines.value.find(item => item.source.data.value?.blocked_reason);
  if (!line) return '';
  const code = line.source.data.value.blocked_reason;
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  return t(BLOCKED[code] || 'CRM_AI_TEAM.CURATOR.BLOCKED.OTHER');
});
const remaining = computed(() => {
  const line = lines.value.find(
    item => typeof item.source.data.value?.remaining_cents === 'number'
  );
  return line ? line.source.data.value.remaining_cents : null;
});
const overBudget = computed(
  () => remaining.value !== null && totalCents.value > remaining.value
);

const canStart = computed(
  () =>
    !fieldsProblem.value &&
    !isLoading.value &&
    !failedLines.value.length &&
    !blocked.value &&
    toStart.value.length > 0 &&
    !isStarting.value
);

// The reading is asked for even when it is not chosen: it tells what runs now
// and how the last one ended.
const loadReading = options => reading.load(options);
const loadLookup = options =>
  pending.value ? lookup.load(options) : lookup.stop();

let typing = null;
const stopTyping = () => {
  if (typing) clearTimeout(typing);
  typing = null;
};
// The fields changed: the numbers on the screen are no longer theirs. which:
// the readings to count again; a change while others wait counts them all.
let waiting = new Set();
const LOADERS = { reading: loadReading, pending: loadLookup };
const changed = (which, wait = 0) => {
  stopTyping();
  confirming.value = false;
  which.forEach(name => waiting.add(name));
  if (fieldsProblem.value) {
    reading.stop();
    lookup.stop();
    return;
  }
  if (waiting.has('reading')) reading.wait();
  if (waiting.has('pending') && pending.value) lookup.wait();
  const run = () => {
    const names = [...waiting];
    waiting = new Set();
    names.forEach(name => LOADERS[name]());
  };
  if (wait) typing = setTimeout(run, wait);
  else run();
};
const BOTH = ['reading', 'pending'];
watch([period, someInboxes], () => changed(BOTH));
watch([from, to, inboxIds, () => props.limit, () => props.limitValid], () =>
  changed(BOTH, TYPING_MS)
);
watch([learnOn, evaluateOn], () => changed(['reading']));
watch(pending, () => changed(['pending']));
watch([statuses, again], () => changed(['pending'], TYPING_MS));
watch(model, () => {
  confirming.value = false;
});
// A reading that ends (or starts) meanwhile changes what the yes would start:
// the person has to ask again.
watch(
  () => toStart.value.map(line => line.key).join(),
  () => {
    if (!isStarting.value) confirming.value = false;
  }
);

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
      confirmed_cents: reading.data.value.total_cents,
    });
    emit('started', data);
    loadReading({ quiet: true });
    return data.queued;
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
      reading.data.value = error.response.data;
    }
    return null;
  }
};
const startLookup = async ({ option, afterReading }) => {
  try {
    const { data } = await CrmConversationAnalysesAPI.analyzeMany(
      pendingFilters(),
      { provider: option.provider, model: option.model }
    );
    pendingProgress.value?.track(data.run);
    loadLookup({ quiet: true });
    return data.queued;
  } catch (error) {
    const problem = requestErrorText(t, error);
    useAlert(
      afterReading
        ? t('CRM_AI_TEAM.CURATOR.PENDING_READING.NOT_STARTED', { problem })
        : problem
    );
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
  const names = toStart.value.map(line => line.key);
  const option = chosenModel.value;
  isStarting.value = true;
  try {
    let queued = 0;
    // The one the API may refuse for its cost goes first: then nothing started.
    if (names.includes('reading')) {
      queued = await startReading();
      if (queued === null) return;
    }
    confirming.value = false;
    if (names.includes('pending')) {
      const more = await startLookup({
        option,
        afterReading: names.includes('reading'),
      });
      if (more === null) return;
      queued = names.includes('reading') ? null : more;
    }
    useAlert(
      queued === null
        ? t('CRM_AI_TEAM.CURATOR.STARTED_BOTH')
        : t('CRM_AI_TEAM.CURATOR.STARTED', { count: number(queued) }, queued)
    );
  } finally {
    isStarting.value = false;
  }
};

const suggestionsRoute = computed(() => accountScopedRoute('crm_ai_knowledge'));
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
      v-model:model="model"
      :options="models"
      :disabled="isStarting"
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
    <div v-else-if="failedLines.length" class="flex flex-col items-start gap-2">
      <p role="alert" class="m-0 text-sm break-words text-n-ruby-11">
        {{ t('CRM_AI_TEAM.CURATOR.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_TEAM.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="failedLines.forEach(line => line.source.load())"
      />
    </div>
    <template v-else-if="isCounted">
      <div
        class="flex flex-col min-w-0 gap-2 p-3 rounded-lg bg-n-alpha-2"
        data-testid="ai-team-curator-estimate"
      >
        <div
          v-for="line in lines"
          :key="line.key"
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
        </div>
        <template v-if="toStart.length > 1">
          <p
            class="flex flex-wrap justify-between pt-2 m-0 text-sm font-medium border-t gap-x-3 border-n-weak text-n-slate-12"
            data-testid="ai-team-curator-total"
          >
            <span>{{ t('CRM_AI_TEAM.CURATOR.TOTAL_COST') }}</span>
            <span class="tabular-nums">{{ money(totalCents) }}</span>
          </p>
          <p class="m-0 text-xs break-words text-n-slate-11">
            {{ t('CRM_AI_TEAM.CURATOR.TWO_READINGS') }}
          </p>
        </template>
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
          {{ t('CRM_AI_TEAM.CURATOR.CONFIRM', { amount: money(totalCents) }) }}
        </p>
        <ul class="m-0 ltr:pl-4 rtl:pr-4">
          <li v-for="line in toStart" :key="line.key" class="break-words">
            {{
              line.key === 'reading'
                ? t('CRM_AI_TEAM.CURATOR.CONFIRM_READING', {
                    work: line.label,
                    conversations: conversations(line.count),
                    cap: money(reading.data.value.cap_cents),
                  })
                : t('CRM_AI_TEAM.CURATOR.CONFIRM_PENDING', {
                    work: line.label,
                    conversations: conversations(line.count),
                  })
            }}
          </li>
        </ul>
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
      @finished="loadLookup()"
    />
    <AiTeamCuratorReadingStatus
      :running="readingRuns"
      :last-run="reading.data.value?.last_run || null"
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
