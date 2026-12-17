<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiEvolutionAPI from 'dashboard/api/crmAiEvolution';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import CrmEmptyState from '../components/CrmEmptyState.vue';
import {
  ROUTES as AI_AGENT_ROUTES,
  TABS as AI_AGENT_TABS,
} from '../aiAgents/helpers';

// Evolução da IA (administrators): per agent, this period against the one
// before, and the list of places where the AI failed. Read only: every
// failure links to its conversation.
const { t, te, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const PERIODS = [7, 30, 90];
const DEFAULT_PERIOD_INDEX = 1;
const SEPARATOR = ' · ';
const METRICS = ['replies', 'handoffs', 'errors'];

const activeIndex = ref(DEFAULT_PERIOD_INDEX);
const summary = ref(null);
const isLoading = ref(true);
const hasError = ref(false);

const days = computed(() => PERIODS[activeIndex.value]);

const tabs = computed(() =>
  PERIODS.map(value => ({
    key: String(value),
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`CRM_AI_EVOLUTION.PERIODS.DAYS_${value}`),
  }))
);

const agents = computed(() => summary.value?.agents || []);
const failures = computed(() => summary.value?.failures || []);
const errorsByCode = computed(() => summary.value?.errors_by_code || []);
const isEmpty = computed(
  () =>
    !agents.value.length && !failures.value.length && !errorsByCode.value.length
);

const historyRoute = computed(() =>
  accountScopedRoute(AI_AGENT_ROUTES.INDEX, {}, { tab: AI_AGENT_TABS.COSTS })
);

const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);

const formatDate = value =>
  value ? dateFormat.value.format(new Date(value)) : '';

// A code shown with the label of its screen, or as is when unknown.
const labelOr = (key, fallback, params = {}) =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  te(key) ? t(key, params) : fallback;

const upper = value => String(value).toUpperCase();

const reasonLabel = reason =>
  labelOr(`CRM_AI_AGENTS.REASONS.${upper(reason)}`, reason);

const featureLabel = feature =>
  labelOr(`CRM_AI.FEATURES.${upper(feature)}`, feature);

const errorCodeLabel = code => {
  if (!code) return t('CRM_AI_EVOLUTION.FAILURES.NO_CODE');
  return labelOr(
    `CRM_AI.USAGE.ERROR_CODE.${upper(code)}`,
    t('CRM_AI.USAGE.ERROR_CODE.OTHER', { code }),
    { code }
  );
};

const METRIC_LABELS = {
  replies: () => t('CRM_AI_EVOLUTION.METRICS.REPLIES'),
  handoffs: () => t('CRM_AI_EVOLUTION.METRICS.HANDOFFS'),
  errors: () => t('CRM_AI_EVOLUTION.METRICS.ERRORS'),
};

const metricValue = (agent, metric) => agent.current?.[metric] ?? 0;

const changeText = (agent, metric) => {
  const diff = metricValue(agent, metric) - (agent.previous?.[metric] ?? 0);
  if (diff > 0) return t('CRM_AI_EVOLUTION.CHANGE.MORE', { count: diff });
  if (diff < 0) {
    return t('CRM_AI_EVOLUTION.CHANGE.LESS', { count: Math.abs(diff) });
  }
  return t('CRM_AI_EVOLUTION.CHANGE.SAME');
};

const reasonsOf = agent =>
  Object.entries(agent.current?.handoffs_by_reason || {})
    .filter(([, count]) => count > 0)
    .sort((a, b) => b[1] - a[1])
    .map(([reason, count]) => ({ reason, count }));

const isError = failure => failure.kind === 'error';

const failureTitle = failure =>
  isError(failure)
    ? [
        t('CRM_AI_EVOLUTION.FAILURES.ERROR', {
          feature: featureLabel(failure.feature),
        }),
        errorCodeLabel(failure.error_code),
      ].join(SEPARATOR)
    : reasonLabel(failure.reason);

const failureMeta = failure =>
  [failure.agent_name, formatDate(failure.created_at)]
    .filter(Boolean)
    .join(SEPARATOR);

const failureKey = (failure, index) =>
  `${failure.kind}-${failure.created_at}-${index}`;

const conversationLink = failure =>
  accountScopedRoute('inbox_conversation', {
    conversation_id: failure.conversation_display_id,
  });

const errorRowLabel = row =>
  [featureLabel(row.feature), errorCodeLabel(row.error_code)].join(SEPARATOR);

// Only the latest request may change the page: a slow answer for the old
// period never replaces the one just chosen.
let lastRequest = 0;

const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  isLoading.value = true;
  hasError.value = false;
  summary.value = null;
  try {
    const { data } = await CrmAiEvolutionAPI.show({ days: days.value });
    if (request !== lastRequest) return;
    summary.value = data;
  } catch (error) {
    if (request === lastRequest) hasError.value = true;
  } finally {
    if (request === lastRequest) isLoading.value = false;
  }
};

const selectTab = tab => {
  activeIndex.value = tabs.value.findIndex(item => item.key === tab.key);
};

watch(activeIndex, () => load(), { immediate: true });
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_EVOLUTION.TITLE')"
    :description="t('CRM_AI_EVOLUTION.DESCRIPTION')"
  >
    <template #tabs>
      <div
        class="max-w-full overflow-x-auto [&_button]:px-2 sm:[&_button]:px-4"
      >
        <TabBar
          :tabs="tabs"
          :initial-active-tab="activeIndex"
          @tab-changed="selectTab"
        />
      </div>
    </template>
    <template #actions>
      <router-link
        :to="historyRoute"
        data-testid="crm-ai-evolution-history"
        class="text-sm break-words text-n-blue-11 hover:underline"
      >
        {{ t('CRM_AI_EVOLUTION.HISTORY_LINK') }}
      </router-link>
    </template>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_EVOLUTION.LOAD_ERROR') }}
      </p>
      <Button
        data-testid="crm-ai-evolution-retry"
        :label="t('CRM_AI_EVOLUTION.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load()"
      />
    </div>
    <CrmEmptyState
      v-else-if="isEmpty"
      data-testid="crm-ai-evolution-empty"
      icon="i-lucide-trending-up"
      :title="t('CRM_AI_EVOLUTION.EMPTY')"
      :hint="t('CRM_AI_EVOLUTION.EMPTY_HINT')"
    />
    <template v-else>
      <p
        data-testid="crm-ai-evolution-period"
        class="mb-0 text-sm break-words text-n-slate-11"
      >
        {{ t('CRM_AI_EVOLUTION.COMPARED', { days: summary.period?.days }) }}
      </p>

      <section class="flex flex-col min-w-0 gap-3">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_AI_EVOLUTION.AGENTS.TITLE') }}
        </h2>
        <p
          v-if="!agents.length"
          class="mb-0 text-sm break-words text-n-slate-11"
        >
          {{ t('CRM_AI_EVOLUTION.AGENTS.EMPTY') }}
        </p>
        <div v-else class="grid min-w-0 gap-3 lg:grid-cols-2">
          <article
            v-for="agent in agents"
            :key="agent.id"
            data-testid="crm-ai-evolution-agent"
            class="flex flex-col min-w-0 gap-3 p-4 border rounded-xl border-n-weak bg-n-solid-1"
          >
            <div class="flex flex-wrap items-center min-w-0 gap-2">
              <h3
                class="min-w-0 mb-0 text-sm font-medium break-words text-n-slate-12"
              >
                {{ agent.name }}
              </h3>
            </div>
            <dl class="grid min-w-0 grid-cols-1 gap-3 mb-0 sm:grid-cols-3">
              <div
                v-for="metric in METRICS"
                :key="metric"
                :data-testid="`crm-ai-evolution-metric-${metric}`"
                class="flex flex-col min-w-0 gap-0.5"
              >
                <dt class="text-xs break-words text-n-slate-11">
                  {{ METRIC_LABELS[metric]() }}
                </dt>
                <dd class="mb-0 text-xl font-medium text-n-slate-12">
                  {{ metricValue(agent, metric) }}
                </dd>
                <dd class="mb-0 text-xs break-words text-n-slate-11">
                  {{ changeText(agent, metric) }}
                </dd>
              </div>
            </dl>
            <p
              v-if="agent.current?.blocked"
              class="mb-0 text-xs break-words text-n-slate-11"
            >
              {{
                t('CRM_AI_EVOLUTION.BLOCKED', { count: agent.current.blocked })
              }}
            </p>
            <div class="flex flex-col min-w-0 gap-1">
              <h4 class="mb-0 text-xs font-medium break-words text-n-slate-12">
                {{ t('CRM_AI_EVOLUTION.REASONS.TITLE') }}
              </h4>
              <ul
                v-if="reasonsOf(agent).length"
                class="flex flex-col gap-1 m-0 list-none"
              >
                <li
                  v-for="item in reasonsOf(agent)"
                  :key="item.reason"
                  data-testid="crm-ai-evolution-reason"
                  class="flex items-start justify-between min-w-0 gap-3 text-xs text-n-slate-11"
                >
                  <span class="min-w-0 break-words">
                    {{ reasonLabel(item.reason) }}
                  </span>
                  <span class="font-medium shrink-0 text-n-slate-12">
                    {{ item.count }}
                  </span>
                </li>
              </ul>
              <p v-else class="mb-0 text-xs break-words text-n-slate-11">
                {{ t('CRM_AI_EVOLUTION.REASONS.EMPTY') }}
              </p>
            </div>
          </article>
        </div>
      </section>

      <section class="flex flex-col min-w-0 gap-3">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_AI_EVOLUTION.FAILURES.TITLE') }}
        </h2>
        <p
          v-if="!failures.length"
          data-testid="crm-ai-evolution-no-failures"
          class="mb-0 text-sm break-words text-n-slate-11"
        >
          {{ t('CRM_AI_EVOLUTION.FAILURES.EMPTY') }}
        </p>
        <ul
          v-else
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <li
            v-for="(failure, index) in failures"
            :key="failureKey(failure, index)"
            data-testid="crm-ai-evolution-failure"
            class="flex items-start gap-3 px-4 py-3"
          >
            <span
              class="flex items-center justify-center rounded-lg size-8 shrink-0"
              :class="
                isError(failure)
                  ? 'bg-n-ruby-3 text-n-ruby-11'
                  : 'bg-n-amber-3 text-n-amber-11'
              "
            >
              <span
                :class="
                  isError(failure) ? 'i-lucide-circle-alert' : 'i-lucide-hand'
                "
                class="size-4"
              />
            </span>
            <div class="flex flex-col flex-1 min-w-0 gap-1">
              <span
                data-testid="crm-ai-evolution-failure-title"
                class="text-sm font-medium break-words"
                :class="isError(failure) ? 'text-n-ruby-11' : 'text-n-amber-11'"
              >
                {{ failureTitle(failure) }}
              </span>
              <span
                v-if="failure.summary"
                class="text-xs break-words text-n-slate-12"
              >
                {{ failure.summary }}
              </span>
              <span class="text-xs break-words text-n-slate-11">
                {{ failureMeta(failure) }}
              </span>
              <router-link
                v-if="failure.conversation_display_id"
                :to="conversationLink(failure)"
                class="self-start text-xs break-words text-n-blue-11 hover:underline"
              >
                {{
                  t('CRM_AI_EVOLUTION.FAILURES.OPEN_CONVERSATION', {
                    id: failure.conversation_display_id,
                  })
                }}
              </router-link>
              <span
                v-else-if="isError(failure)"
                class="text-xs break-words text-n-slate-11"
              >
                {{ t('CRM_AI_EVOLUTION.FAILURES.NO_CONVERSATION') }}
              </span>
            </div>
          </li>
        </ul>
      </section>

      <section class="flex flex-col min-w-0 gap-3">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_AI_EVOLUTION.ERRORS_BY_CODE.TITLE') }}
        </h2>
        <p
          v-if="!errorsByCode.length"
          class="mb-0 text-sm break-words text-n-slate-11"
        >
          {{ t('CRM_AI_EVOLUTION.ERRORS_BY_CODE.EMPTY') }}
        </p>
        <ul
          v-else
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <li
            v-for="row in errorsByCode"
            :key="`${row.feature}-${row.error_code}`"
            data-testid="crm-ai-evolution-error-code"
            class="flex items-start justify-between min-w-0 gap-3 px-4 py-2 text-sm"
          >
            <span class="min-w-0 break-words text-n-slate-12">
              {{ errorRowLabel(row) }}
            </span>
            <span class="font-medium shrink-0 text-n-ruby-11">
              {{ row.count }}
            </span>
          </li>
        </ul>
      </section>
    </template>
  </CrmPageLayout>
</template>
