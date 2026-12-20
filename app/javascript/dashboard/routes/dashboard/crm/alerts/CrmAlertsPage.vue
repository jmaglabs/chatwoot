<script setup>
import { computed, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import CrmPageLayout from '../components/CrmPageLayout.vue';
import CrmEmptyState from '../components/CrmEmptyState.vue';
import CrmBudgetAlert from './CrmBudgetAlert.vue';
import CaseReminderSettings from './CaseReminderSettings.vue';
import GiveBackGuidanceDialog from './GiveBackGuidanceDialog.vue';
import PendingQuestion from './PendingQuestion.vue';
import { apiErrorMessage } from '../aiAgents/helpers';
import { CASE_ROUTE } from '../supportCaseRoutes';
import { ACTION_CLASS, LABEL_CLASS } from './alertActions';

// Central de alertas: everything the AI handed to people, in one list.
// - "Passou para a equipe" (handoff): the AI passed the conversation to people
//   and stays quiet in it until someone gives it back.
// - "Caso aberto pela IA" (case): the AI opened a case for the team to solve.
// - "Gasto de IA" (budget, only for administrators): the spending got close to
//   the monthly limit, or the limit ended and the AI stopped.
// "New" waits for someone; "Attending" has a person on it; "History" lists
// handoffs given back to the AI and resolved cases. Only the AI opens cases.
// Each alert has two actions, side by side: "Assumir" and "Devolver com
// orientação", which gives a handoff back, or answers a case, with what the AI
// should know or do; the AI goes on with the customer right away. There is no
// giving back to the AI without guidance.
const { t, locale } = useI18n();
const route = useRoute();
const router = useRouter();
const store = useStore();
const { accountScopedRoute } = useAccount();
const { isAdmin } = useAdmin();
const summary = useMapGetter('crmAlerts/getSummary');

const HANDOFF = 'handoff';
const CASE = 'case';
const BUDGET = 'budget';
const TYPES = computed(() => [
  'all',
  HANDOFF,
  CASE,
  ...(isAdmin.value ? [BUDGET] : []),
]);

const TABS = [
  { key: 'open', handoff: ['open'], case: ['open'], budget: 'open' },
  { key: 'acknowledged', handoff: ['acknowledged'], case: ['acknowledged'] },
  {
    key: 'released',
    handoff: ['released'],
    case: ['resolved'],
    budget: 'released',
  },
];

const activeIndex = ref(0);
const handoffs = ref([]);
const cases = ref([]);
const budgetAlerts = ref([]);
const casesNextPage = ref(null);
const isLoading = ref(true);
const isLoadingMore = ref(false);
const hasError = ref(false);
const busyKey = ref(null);
const guidanceDialog = useTemplateRef('guidanceDialog');

const activeTab = computed(() => TABS[activeIndex.value]);
const typeFilter = computed(() =>
  TYPES.value.includes(route.query?.type) ? route.query.type : 'all'
);
const conversationFilter = computed(() => route.query?.conversation || null);

const tabs = computed(() =>
  TABS.map(tab => ({
    key: tab.key,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`CRM_ALERTS.TABS.${tab.key.toUpperCase()}`),
    count: tab.key === 'released' ? undefined : summary.value[tab.key],
  }))
);

const typeOptions = computed(() =>
  TYPES.value.map(type => ({
    type,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`CRM_ALERTS.FILTER.${type.toUpperCase()}`),
  }))
);

const wants = type => typeFilter.value === 'all' || typeFilter.value === type;

const alerts = computed(() =>
  [
    ...(wants(HANDOFF)
      ? handoffs.value.map(item => ({ ...item, kind: HANDOFF }))
      : []),
    ...(wants(CASE) ? cases.value.map(item => ({ ...item, kind: CASE })) : []),
    ...(wants(BUDGET)
      ? budgetAlerts.value.map(item => ({ ...item, kind: BUDGET }))
      : []),
  ].sort((a, b) => new Date(b.created_at) - new Date(a.created_at))
);

const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);

const emptyTitle = computed(() =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_ALERTS.EMPTY.${activeTab.value.key.toUpperCase()}`)
);

const formatDate = value =>
  value ? dateFormat.value.format(new Date(value)) : '';

const rowKey = alert => `${alert.kind}-${alert.id}`;

// A kind whose module is off for the account answers 403: it just has no rows.
const isUnavailable = error => error?.response?.status === 403;

const fetchHandoffs = async () => {
  const { data } = await CrmAiAgentsAPI.getHandoffs({
    status: activeTab.value.handoff,
  });
  const rows = data.payload || [];
  if (!conversationFilter.value) return rows;
  return rows.filter(
    row => String(row.conversation_id) === String(conversationFilter.value)
  );
};

const fetchCases = async (page = 1) => {
  const params = { status: activeTab.value.case, page };
  if (conversationFilter.value) {
    params.conversation_id = conversationFilter.value;
  }
  const { data } = await SupportCasesAPI.list(params);
  return { rows: data.payload || [], nextPage: data.next_page || null };
};

// They belong to the account, not to a conversation, and nobody "attends" one.
const wantsBudget = () =>
  isAdmin.value &&
  wants(BUDGET) &&
  activeTab.value.budget &&
  !conversationFilter.value;

const fetchBudgetAlerts = async () => {
  const { data } = await CrmAiAgentsAPI.getBudgetAlerts({
    status: activeTab.value.budget,
  });
  return data.payload || [];
};

const skipped = () => Promise.resolve(null);

// Only the latest request may change the list: an older answer (another tab,
// filter, or a refresh overtaken by a newer one) is dropped.
let lastRequest = 0;

const load = async ({ quiet = false } = {}) => {
  lastRequest += 1;
  const request = lastRequest;
  if (!quiet) isLoading.value = true;
  hasError.value = false;
  const [handoffResult, caseResult, budgetResult] = await Promise.allSettled([
    wants(HANDOFF) ? fetchHandoffs() : skipped(),
    wants(CASE) ? fetchCases() : skipped(),
    wantsBudget() ? fetchBudgetAlerts() : skipped(),
  ]);
  if (request !== lastRequest) return;

  const failed = [handoffResult, caseResult, budgetResult].some(
    result => result.status === 'rejected' && !isUnavailable(result.reason)
  );
  if (failed) {
    hasError.value = true;
  } else {
    handoffs.value =
      handoffResult.status === 'fulfilled' ? handoffResult.value || [] : [];
    const caseValue = caseResult.status === 'fulfilled' && caseResult.value;
    cases.value = caseValue ? caseValue.rows : [];
    casesNextPage.value = caseValue ? caseValue.nextPage : null;
    budgetAlerts.value =
      budgetResult.status === 'fulfilled' ? budgetResult.value || [] : [];
  }
  isLoading.value = false;
};

const loadMoreCases = async () => {
  const request = lastRequest;
  isLoadingMore.value = true;
  try {
    const { rows, nextPage } = await fetchCases(casesNextPage.value);
    if (request !== lastRequest) return;
    const known = new Set(cases.value.map(item => item.id));
    cases.value = [...cases.value, ...rows.filter(row => !known.has(row.id))];
    casesNextPage.value = nextPage;
  } catch (error) {
    useAlert(t('CRM_ALERTS.LOAD_ERROR'));
  } finally {
    isLoadingMore.value = false;
  }
};

const refreshAll = () => {
  store.dispatch('crmAlerts/fetchSummary');
  load({ quiet: true });
};

const conversationRoute = alert =>
  accountScopedRoute('inbox_conversation', {
    conversation_id: alert.conversation_id,
  });

const caseRoute = alert => accountScopedRoute(CASE_ROUTE, { caseId: alert.id });

const typeLabel = alert =>
  alert.kind === CASE
    ? t('CRM_ALERTS.TYPES.CASE')
    : t('CRM_ALERTS.TYPES.HANDOFF');

const reasonLabel = alert =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_AGENTS.REASONS.${alert.reason.toUpperCase()}`);

const handoffStatusLine = alert => {
  if (alert.status === 'released') {
    return alert.released_by_name
      ? t('CRM_ALERTS.GIVEN_BACK_BY', {
          name: alert.released_by_name,
          date: formatDate(alert.released_at),
        })
      : t('CRM_ALERTS.GIVEN_BACK_ON_RESOLVE', {
          date: formatDate(alert.released_at),
        });
  }
  if (alert.status === 'acknowledged' && alert.acknowledged_by_name) {
    return t('CRM_ALERTS.ATTENDED_BY', {
      name: alert.acknowledged_by_name,
      date: formatDate(alert.acknowledged_at),
    });
  }
  return alert.assignee_name
    ? t('CRM_ALERTS.ASSIGNED_TO', { name: alert.assignee_name })
    : t('CRM_ALERTS.UNASSIGNED');
};

const caseStatusLine = alert => {
  const state = alert.attention || alert.waiting_on;
  if (state && alert.status !== 'resolved') {
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    return t(`CRM_ALERTS.CASE_STATE.${state.toUpperCase()}`);
  }
  if (alert.status === 'resolved') {
    return t('CRM_ALERTS.CASE_RESOLVED', {
      date: formatDate(alert.resolved_at),
    });
  }
  if (alert.status === 'acknowledged') {
    return t('CRM_ALERTS.CASE_TAKEN_BY', {
      name: alert.acknowledged_by_name || '',
      date: formatDate(alert.acknowledged_at),
    });
  }
  return t('CRM_ALERTS.CASE_NOT_TAKEN');
};

const statusLine = alert =>
  alert.kind === CASE ? caseStatusLine(alert) : handoffStatusLine(alert);

const LISTS = { [HANDOFF]: handoffs, [CASE]: cases, [BUDGET]: budgetAlerts };

const runAction = async (alert, request, message) => {
  busyKey.value = rowKey(alert);
  try {
    const response = await request(alert.id);
    const list = LISTS[alert.kind];
    list.value = list.value.filter(item => item.id !== alert.id);
    store.dispatch('crmAlerts/fetchSummary');
    useAlert(typeof message === 'function' ? message(response) : message);
    return true;
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_ALERTS.ERROR')));
    // The alert may have changed meanwhile (given back, taken by someone).
    refreshAll();
    return false;
  } finally {
    busyKey.value = null;
  }
};

const attend = async alert => {
  const done = await runAction(
    alert,
    id => CrmAiAgentsAPI.acknowledgeHandoff(id),
    t('CRM_ALERTS.ATTENDED')
  );
  if (done) router.push(conversationRoute(alert));
};

const takeCase = async alert => {
  const done = await runAction(
    alert,
    id => SupportCasesAPI.acknowledge(id),
    t('CRM_ALERTS.CASE_TAKEN')
  );
  if (done) router.push(caseRoute(alert));
};

// A case waiting for its message or for the customer takes no answer now.
const canGuideCase = alert =>
  alert.status !== 'resolved' && !alert.waiting_on && !alert.pilot_origin;

// Two actions share the line in halves; one alone takes the whole line.
const actionColumns = alert => {
  const take = alert.status === 'open';
  const guide = alert.kind === CASE ? canGuideCase(alert) : true;
  return take && guide ? 'grid-cols-2' : 'grid-cols-1';
};

// The short line of what the AI could not answer. A case without its own
// line falls back to its title, which the card already shows.
const pendingQuestion = alert => {
  const line = alert.pending_question || '';
  return alert.kind === CASE && line === alert.title ? '' : line;
};

const openGuidance = alert =>
  guidanceDialog.value.open({
    kind: alert.kind,
    id: alert.id,
    conversationId: alert.conversation_id,
    question: alert.pending_question || '',
    summary: alert.kind === CASE ? alert.details : alert.summary,
  });

// A handoff leaves the list; a case stays, now waiting for its message.
const guided = chosen => {
  if (chosen.kind === HANDOFF) {
    handoffs.value = handoffs.value.filter(item => item.id !== chosen.id);
  }
  refreshAll();
};

const acknowledgeBudget = alert =>
  runAction(
    alert,
    id => CrmAiAgentsAPI.acknowledgeBudgetAlert(id),
    t('CRM_ALERTS.BUDGET.ACKNOWLEDGED')
  );

const selectTab = tab => {
  activeIndex.value = TABS.findIndex(item => item.key === tab.key);
};

const replaceQuery = changes => {
  const query = { ...route.query, ...changes };
  Object.keys(query).forEach(key => {
    if (query[key] === undefined) delete query[key];
  });
  router.replace({ query });
};

const selectType = type =>
  replaceQuery({ type: type === 'all' ? undefined : type });

const clearConversation = () => replaceQuery({ conversation: undefined });

watch([activeIndex, typeFilter, conversationFilter, isAdmin], () => load(), {
  immediate: true,
});
useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, refreshAll);
useEmitter(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, refreshAll);
useEmitter(BUS_EVENTS.CRM_AI_BUDGET_ALERT_UPDATED, refreshAll);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, refreshAll);
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_ALERTS.TITLE')"
    :description="t('CRM_ALERTS.DESCRIPTION')"
  >
    <template v-if="isAdmin" #actions>
      <CaseReminderSettings />
    </template>
    <template #tabs>
      <div class="flex flex-wrap items-center gap-x-3 gap-y-2 min-w-0">
        <div class="max-w-full overflow-x-auto">
          <TabBar
            :tabs="tabs"
            :initial-active-tab="activeIndex"
            @tab-changed="selectTab"
          />
        </div>
        <div class="flex flex-wrap items-center gap-2 min-w-0">
          <!-- One compact picker instead of a row of buttons: it never wraps
               on a 320px phone. The choice stays in the address (?type=). -->
          <label
            class="relative inline-flex items-center h-8 max-w-full min-w-0 gap-1 mb-0 text-sm rounded-lg ps-3 bg-n-alpha-2 text-n-slate-11 hover:bg-n-alpha-3 focus-within:outline focus-within:outline-1 focus-within:outline-n-brand"
          >
            <span class="shrink-0">{{ t('CRM_ALERTS.FILTER.TYPE') }}</span>
            <!-- The global select style draws its own arrow and border; this
                 one sits inside the pill, with the chevron icon below. -->
            <select
              data-testid="crm-alert-type-filter"
              :value="typeFilter"
              :aria-label="t('CRM_ALERTS.FILTER.LABEL')"
              class="!w-auto min-w-0 !h-8 !p-0 ltr:!pr-8 rtl:!pl-8 !m-0 !border-0 !rounded-lg !bg-transparent !bg-none !shadow-none !outline-none appearance-none text-sm font-medium text-n-slate-12 cursor-pointer"
              @change="selectType($event.target.value)"
            >
              <option
                v-for="option in typeOptions"
                :key="option.type"
                :value="option.type"
              >
                {{ option.label }}
              </option>
            </select>
            <span
              aria-hidden="true"
              class="absolute pointer-events-none i-lucide-chevron-down size-4 end-2.5 text-n-slate-11"
            />
          </label>
          <Button
            v-if="conversationFilter"
            data-testid="crm-alert-conversation-filter"
            :label="
              t('CRM_ALERTS.FILTER.CONVERSATION', { id: conversationFilter })
            "
            icon="i-lucide-x"
            variant="faded"
            color="slate"
            size="sm"
            type="button"
            @click="clearConversation"
          />
        </div>
      </div>
    </template>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_ALERTS.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AGENTS.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load()"
      />
    </div>
    <CrmEmptyState
      v-else-if="!alerts.length"
      data-testid="crm-alerts-empty"
      icon="i-lucide-bell-ring"
      :title="emptyTitle"
    />
    <template v-else>
      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <li
          v-for="alert in alerts"
          :key="rowKey(alert)"
          data-testid="crm-alert-row"
          :data-kind="alert.kind"
          class="flex flex-wrap items-start gap-3 px-4 py-3"
        >
          <CrmBudgetAlert
            v-if="alert.kind === 'budget'"
            :alert="alert"
            :is-busy="busyKey === rowKey(alert)"
            :disabled="busyKey !== null"
            @acknowledge="acknowledgeBudget(alert)"
          />
          <template v-else>
            <span
              class="flex items-center justify-center rounded-lg size-8 shrink-0"
              :class="
                alert.status === 'open'
                  ? 'bg-n-amber-3 text-n-amber-11'
                  : 'bg-n-alpha-2 text-n-slate-11'
              "
            >
              <span
                :class="{
                  'i-lucide-clipboard-list': alert.kind === 'case',
                  'i-lucide-bell-ring':
                    alert.kind === 'handoff' && alert.status === 'open',
                  'i-lucide-bell':
                    alert.kind === 'handoff' && alert.status !== 'open',
                }"
                class="size-4"
              />
            </span>
            <div class="flex flex-col grow shrink basis-56 min-w-0 gap-1">
              <span
                data-testid="crm-alert-type"
                class="self-start max-w-full px-2 py-0.5 text-xs font-medium break-words rounded-md"
                :class="
                  alert.kind === 'case'
                    ? 'bg-n-iris-3 text-n-iris-11'
                    : 'bg-n-teal-3 text-n-teal-11'
                "
              >
                {{ typeLabel(alert) }}
              </span>
              <router-link
                :to="conversationRoute(alert)"
                data-testid="crm-alert-conversation"
                class="text-sm font-medium break-words text-n-slate-12 hover:underline"
              >
                #{{ alert.conversation_id }} ·
                {{ alert.contact_name || t('CRM_ALERTS.NO_CONTACT') }}
              </router-link>
              <span class="text-xs break-words text-n-slate-11">
                <template v-if="alert.kind === 'handoff'">
                  {{ reasonLabel(alert) }}
                  <template v-if="alert.agent_name">
                    · {{ alert.agent_name }}
                  </template>
                  ·
                </template>
                <template v-if="alert.inbox_name">
                  {{ alert.inbox_name }} ·
                </template>
                {{ formatDate(alert.created_at) }}
              </span>
              <PendingQuestion
                v-if="pendingQuestion(alert)"
                :question="pendingQuestion(alert)"
                compact
                data-testid="crm-alert-question"
              />
              <router-link
                v-if="alert.kind === 'case'"
                :to="caseRoute(alert)"
                data-testid="crm-alert-summary"
                class="text-sm font-medium break-words text-n-slate-12 hover:underline"
              >
                {{ alert.title }}
              </router-link>
              <p
                v-else-if="alert.summary"
                data-testid="crm-alert-summary"
                class="mb-0 text-sm break-words whitespace-pre-line text-n-slate-12"
              >
                {{ alert.summary }}
              </p>
              <span
                data-testid="crm-alert-status"
                class="text-xs break-words text-n-slate-11"
              >
                {{ statusLine(alert) }}
              </span>
            </div>
            <div
              v-if="alert.kind === 'case'"
              data-testid="crm-alert-actions"
              class="grid w-full gap-2 sm:w-auto"
              :class="actionColumns(alert)"
            >
              <Button
                v-if="alert.status === 'open'"
                data-testid="crm-alert-take-case"
                size="sm"
                type="button"
                :class="ACTION_CLASS"
                :is-loading="busyKey === rowKey(alert)"
                :disabled="busyKey !== null"
                @click="takeCase(alert)"
              >
                <span :class="LABEL_CLASS">{{ t('CRM_ALERTS.ATTEND') }}</span>
              </Button>
              <Button
                v-if="canGuideCase(alert)"
                data-testid="crm-alert-guide"
                :variant="alert.status === 'open' ? 'faded' : 'solid'"
                :color="alert.status === 'open' ? 'slate' : 'blue'"
                size="sm"
                type="button"
                :class="ACTION_CLASS"
                :disabled="busyKey !== null"
                @click="openGuidance(alert)"
              >
                <span :class="LABEL_CLASS">
                  {{ t('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT') }}
                </span>
              </Button>
              <router-link
                v-else-if="alert.status !== 'open'"
                data-testid="crm-alert-case-details"
                :to="caseRoute(alert)"
                class="inline-flex items-center justify-center w-full h-8 px-3 text-sm font-medium rounded-lg bg-n-alpha-2 text-n-slate-12 hover:bg-n-alpha-3"
              >
                {{ t('CRM_ALERTS.CASE_DETAILS') }}
              </router-link>
            </div>
            <div
              v-else-if="alert.status !== 'released'"
              data-testid="crm-alert-actions"
              class="grid w-full gap-2 sm:w-auto"
              :class="actionColumns(alert)"
            >
              <Button
                v-if="alert.status === 'open'"
                data-testid="crm-alert-attend"
                size="sm"
                type="button"
                :class="ACTION_CLASS"
                :is-loading="busyKey === rowKey(alert)"
                :disabled="busyKey !== null"
                @click="attend(alert)"
              >
                <span :class="LABEL_CLASS">{{ t('CRM_ALERTS.ATTEND') }}</span>
              </Button>
              <Button
                data-testid="crm-alert-guide"
                :variant="alert.status === 'open' ? 'faded' : 'solid'"
                :color="alert.status === 'open' ? 'slate' : 'blue'"
                size="sm"
                type="button"
                :class="ACTION_CLASS"
                :disabled="busyKey !== null"
                @click="openGuidance(alert)"
              >
                <span :class="LABEL_CLASS">
                  {{ t('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT') }}
                </span>
              </Button>
            </div>
          </template>
        </li>
      </ul>
      <div v-if="casesNextPage && wants('case')" class="flex justify-center">
        <Button
          data-testid="crm-alert-more-cases"
          :label="t('CRM_ALERTS.MORE_CASES')"
          variant="faded"
          color="slate"
          size="sm"
          type="button"
          :is-loading="isLoadingMore"
          @click="loadMoreCases"
        />
      </div>
    </template>
    <GiveBackGuidanceDialog
      ref="guidanceDialog"
      @done="guided"
      @failed="refreshAll"
    />
  </CrmPageLayout>
</template>
