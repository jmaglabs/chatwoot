<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiBackgroundRunsAPI from 'dashboard/api/crmAiBackgroundRuns';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmEmptyState from '../../components/CrmEmptyState.vue';
import { aiErrorLabel, formatUsd } from '../../../settings/crmAi/helpers';
import { ACTIVITY_TABS, ROUTES, formatDate } from '../helpers';
import {
  KNOWLEDGE_KINDS,
  durationText,
  kindName,
  rowSummary,
  skipText,
  withoutScoreText,
} from '../backgroundRuns';

// Execuções > Em segundo plano: AI work that is not a customer reply (daily
// learning, reviews, classifications...), with start, end, items, tokens and
// cost. Filters by type and by day live in the address (tipo, dia, periodo),
// apart from the ones of the Execuções tab.
const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const PERIODS = [1, 7, 30, 90];
const DEFAULT_PERIOD = 7;
const DAY_FORMAT = /^\d{4}-\d{2}-\d{2}$/;
const SEPARATOR = ' · ';
const SELECT_CLASS =
  'w-full h-9 py-0 mb-0 text-sm border rounded-lg ltr:pr-6 rtl:pl-6 bg-n-alpha-black2 border-n-weak text-n-slate-12';
const STATUS_CLASSES = {
  ok: 'bg-n-teal-3 text-n-teal-11',
  error: 'bg-n-ruby-3 text-n-ruby-11',
  skipped: 'bg-n-amber-3 text-n-amber-11',
  running: 'bg-n-slate-3 text-n-slate-11',
};
const STATUS_LABELS = {
  ok: () => t('CRM_AI_BACKGROUND.STATUS.OK'),
  error: () => t('CRM_AI_BACKGROUND.STATUS.ERROR'),
  skipped: () => t('CRM_AI_BACKGROUND.STATUS.SKIPPED'),
  running: () => t('CRM_AI_BACKGROUND.STATUS.RUNNING'),
};

const rows = ref([]);
const kinds = ref([]);
const isLoading = ref(true);
const hasError = ref(false);

const kind = computed(() => route.query?.tipo || '');
const day = computed(() =>
  DAY_FORMAT.test(route.query?.dia || '') ? route.query.dia : ''
);
const days = computed(() => {
  const value = Number(route.query?.periodo);
  return PERIODS.includes(value) ? value : DEFAULT_PERIOD;
});

const periods = computed(() =>
  PERIODS.map(value => ({
    value,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`CRM_AI_RUNS.FILTER.DAYS_${value}`),
  }))
);
// The chosen type stays in the list even before a run of it exists.
const kindOptions = computed(() =>
  [...new Set([...kinds.value, kind.value].filter(Boolean))].map(value => ({
    value,
    label: kindName(t, value),
  }))
);

const setFilter = changes => {
  const query = { ...route.query, ...changes };
  Object.keys(query).forEach(key => {
    if (!query[key]) delete query[key];
  });
  router.replace({ query });
};

// Only the latest request may change the list.
let lastRequest = 0;
const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiBackgroundRunsAPI.list({
      kind: kind.value,
      date: day.value,
      days: days.value,
    });
    if (request !== lastRequest) return;
    rows.value = data.payload || [];
    kinds.value = data.meta?.kinds || [];
  } catch (error) {
    if (request === lastRequest) hasError.value = true;
  } finally {
    if (request === lastRequest) isLoading.value = false;
  }
};

watch([kind, day, days], load, { immediate: true });

const number = value =>
  new Intl.NumberFormat(locale.value.replace('_', '-')).format(value || 0);
const date = value => formatDate(value, locale.value);
const time = value =>
  value
    ? new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
        timeStyle: 'short',
      }).format(new Date(value))
    : '';
const dayText = value =>
  new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
    dateStyle: 'short',
    timeZone: 'UTC',
  }).format(new Date(`${value}T12:00:00Z`));

const whenText = row => {
  if (row.grouped) {
    return t('CRM_AI_BACKGROUND.GROUPED.WHEN', {
      day: dayText(row.day),
      first: time(row.started_at),
      last: time(row.finished_at),
    });
  }
  if (!row.finished_at) {
    return t('CRM_AI_BACKGROUND.STARTED', { start: date(row.started_at) });
  }
  const parts = [
    t('CRM_AI_BACKGROUND.WHEN', {
      start: date(row.started_at),
      end: time(row.finished_at),
    }),
    durationText(t, row.duration_seconds),
  ];
  return parts.filter(Boolean).join(SEPARATOR);
};

const numbersText = row =>
  t('CRM_AI_BACKGROUND.NUMBERS', {
    items: t(
      'CRM_AI_BACKGROUND.ITEMS',
      { n: row.items_processed },
      row.items_processed
    ),
    tokens: number((row.input_tokens || 0) + (row.output_tokens || 0)),
    cost: formatUsd(row.cost_cents, locale.value),
  });

const statusOf = row => (STATUS_CLASSES[row.status] ? row.status : 'ok');

const noteText = row => {
  if (row.status === 'skipped') return skipText(t, row.skip_reason);
  if (row.status === 'error' && row.error_code) {
    return aiErrorLabel(t, row.error_code);
  }
  if (row.failed_calls > 0) {
    return t(
      'CRM_AI_BACKGROUND.FAILED_CALLS',
      { n: row.failed_calls },
      row.failed_calls
    );
  }
  return row.grouped ? t('CRM_AI_BACKGROUND.GROUPED.NOTE') : '';
};

// Where the result is: the summary of the audit, the conversations audited
// by hand, or the suggestions waiting for an administrator.
const AUDIT_LINKS = {
  daily_audit: ACTIVITY_TABS.SUMMARY,
  audit_on_demand: ACTIVITY_TABS.CONVERSATIONS,
};
const linkOf = row => {
  if (AUDIT_LINKS[row.kind] && row.status === 'ok' && !row.grouped) {
    return {
      to: accountScopedRoute(
        ROUTES.ACTIVITY,
        {},
        { aba: AUDIT_LINKS[row.kind] }
      ),
      label: t('CRM_AI_BACKGROUND.LINKS.AUDIT'),
    };
  }
  if (row.grouped || row.items_created <= 0) return null;
  if (!KNOWLEDGE_KINDS.includes(row.kind)) return null;
  return {
    to: accountScopedRoute(ROUTES.KNOWLEDGE),
    label: t('CRM_AI_BACKGROUND.LINKS.SUGGESTIONS'),
  };
};
const BUDGET_REASONS = ['over_budget', 'blocked_budget'];
const costsLink = computed(() =>
  accountScopedRoute(ROUTES.ACTIVITY, {}, { aba: ACTIVITY_TABS.COSTS })
);
const showsCosts = row =>
  row.status === 'skipped' && BUDGET_REASONS.includes(row.skip_reason);

const items = computed(() =>
  rows.value.map(row => {
    const summary = rowSummary(t, row);
    const kindLabel = kindName(t, row.kind);
    return {
      row,
      status: statusOf(row),
      summary,
      // Skipped and running rows have the type as their summary already.
      kindLabel: kindLabel === summary ? '' : kindLabel,
      when: whenText(row),
      numbers: numbersText(row),
      note: noteText(row),
      withoutScore: withoutScoreText(t, row),
      link: linkOf(row),
      costs: showsCosts(row),
    };
  })
);
</script>

<template>
  <div class="flex flex-col min-w-0 gap-4">
    <div class="flex flex-wrap items-end gap-3">
      <label
        class="flex flex-col w-full min-w-0 gap-1 text-xs sm:w-64 text-n-slate-11"
      >
        {{ t('CRM_AI_BACKGROUND.FILTER.KIND') }}
        <select
          data-testid="background-kind"
          :value="kind"
          :class="SELECT_CLASS"
          @change="setFilter({ tipo: $event.target.value })"
        >
          <option value="">
            {{ t('CRM_AI_BACKGROUND.FILTER.ALL_KINDS') }}
          </option>
          <option
            v-for="option in kindOptions"
            :key="option.value"
            :value="option.value"
          >
            {{ option.label }}
          </option>
        </select>
      </label>
      <label
        class="flex flex-col w-full min-w-0 gap-1 text-xs sm:w-44 text-n-slate-11"
      >
        {{ t('CRM_AI_BACKGROUND.FILTER.DAY') }}
        <input
          data-testid="background-day"
          type="date"
          :value="day"
          :class="SELECT_CLASS"
          class="px-2"
          @change="setFilter({ dia: $event.target.value })"
        />
      </label>
      <label
        v-if="!day"
        class="flex flex-col w-full min-w-0 gap-1 text-xs sm:w-44 text-n-slate-11"
      >
        {{ t('CRM_AI_BACKGROUND.FILTER.PERIOD') }}
        <select
          data-testid="background-period"
          :value="days"
          :class="SELECT_CLASS"
          @change="setFilter({ periodo: $event.target.value })"
        >
          <option
            v-for="period in periods"
            :key="period.value"
            :value="period.value"
          >
            {{ period.label }}
          </option>
        </select>
      </label>
      <Button
        v-else
        data-testid="background-clear-day"
        :label="t('CRM_AI_BACKGROUND.FILTER.CLEAR_DAY')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        @click="setFilter({ dia: '' })"
      />
      <Button
        data-testid="background-refresh"
        :label="t('CRM_AI_BACKGROUND.REFRESH')"
        icon="i-lucide-refresh-cw"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        class="sm:ms-auto"
        :disabled="isLoading"
        @click="load"
      />
    </div>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_BACKGROUND.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AGENTS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <CrmEmptyState
      v-else-if="!items.length"
      data-testid="background-empty"
      icon="i-lucide-clock"
      :title="t('CRM_AI_BACKGROUND.EMPTY')"
      :hint="t('CRM_AI_BACKGROUND.EMPTY_HINT')"
    />
    <ul
      v-else
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="item in items"
        :key="item.row.key"
        data-testid="background-run"
        class="flex flex-col min-w-0 gap-1.5 px-4 py-4"
      >
        <div class="flex flex-wrap items-center gap-2">
          <span
            data-testid="background-run-status"
            class="max-w-full px-2 py-0.5 text-xs font-medium break-words rounded-md"
            :class="STATUS_CLASSES[item.status]"
          >
            {{ STATUS_LABELS[item.status]() }}
          </span>
          <span
            v-if="item.kindLabel"
            data-testid="background-run-kind"
            class="min-w-0 text-xs break-words text-n-slate-11"
          >
            {{ item.kindLabel }}
          </span>
        </div>
        <h3
          data-testid="background-run-summary"
          class="mb-0 text-sm font-medium break-words text-n-slate-12"
        >
          {{ item.summary }}
        </h3>
        <p
          data-testid="background-run-when"
          class="mb-0 text-xs break-words text-n-slate-11"
        >
          {{ item.when }}
        </p>
        <p
          data-testid="background-run-numbers"
          class="mb-0 text-xs break-words text-n-slate-11"
        >
          {{ item.numbers }}
        </p>
        <p
          v-if="item.note"
          data-testid="background-run-note"
          class="mb-0 text-sm break-words text-n-slate-12"
        >
          {{ item.note }}
        </p>
        <p
          v-if="item.withoutScore"
          data-testid="background-run-without-score"
          class="mb-0 text-xs break-words text-n-slate-11"
        >
          {{ item.withoutScore }}
        </p>
        <div class="flex flex-wrap gap-x-4 gap-y-1">
          <RouterLink
            v-if="item.link"
            data-testid="background-run-link"
            :to="item.link.to"
            class="text-sm font-medium break-words text-n-blue-11 hover:underline"
          >
            {{ item.link.label }}
          </RouterLink>
          <RouterLink
            v-if="item.costs"
            data-testid="background-run-costs"
            :to="costsLink"
            class="text-sm font-medium break-words text-n-blue-11 hover:underline"
          >
            {{ t('CRM_AI_BACKGROUND.LINKS.COSTS') }}
          </RouterLink>
        </div>
      </li>
    </ul>
  </div>
</template>
