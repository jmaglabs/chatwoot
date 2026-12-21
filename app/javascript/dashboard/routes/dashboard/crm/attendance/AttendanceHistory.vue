<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import SupportCasesAPI from 'dashboard/api/supportCases';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmEmptyState from '../components/CrmEmptyState.vue';
import CrmBudgetAlert from '../alerts/CrmBudgetAlert.vue';
import PendingQuestion from '../alerts/PendingQuestion.vue';
import { CASE_ROUTE } from '../supportCaseRoutes';

// Histórico (Uso e auditoria da IA > Auditoria; it was a tab of Atendimento):
// what is over, read only. Conversations given back to the AI, cases resolved
// and, for administrators, closed AI spending alerts.
const props = defineProps({
  type: { type: String, default: 'all' },
  conversationId: { type: [String, Number], default: null },
  isAdmin: { type: Boolean, default: false },
});

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const handoffs = ref([]);
const cases = ref([]);
const budgetAlerts = ref([]);
const casesNextPage = ref(null);
const isLoading = ref(true);
const isLoadingMore = ref(false);
const hasError = ref(false);

const wants = kind => props.type === 'all' || props.type === kind;
// Spending alerts belong to the account, not to a conversation.
const wantsBudget = () =>
  props.isAdmin && wants('budget') && !props.conversationId;

const rows = computed(() =>
  [
    ...(wants('handoff')
      ? handoffs.value.map(item => ({ ...item, kind: 'handoff' }))
      : []),
    ...(wants('case')
      ? cases.value.map(item => ({ ...item, kind: 'case' }))
      : []),
    ...(wantsBudget()
      ? budgetAlerts.value.map(item => ({ ...item, kind: 'budget' }))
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
const formatDate = value =>
  value ? dateFormat.value.format(new Date(value)) : '';

const conversationRoute = row =>
  accountScopedRoute('inbox_conversation', {
    conversation_id: row.conversation_id,
  });
const caseRoute = row => accountScopedRoute(CASE_ROUTE, { caseId: row.id });

const reasonLabel = row =>
  // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
  t(`CRM_AI_AGENTS.REASONS.${row.reason.toUpperCase()}`);

const typeLabel = row => {
  if (row.kind === 'case') return t('CRM_ALERTS.TYPES.CASE');
  // A person took the conversation: the AI passed nothing on.
  return row.reason === 'manual'
    ? t('CRM_ATTENDANCE.CARD.WITH_TEAM')
    : t('CRM_ALERTS.TYPES.HANDOFF');
};

const statusLine = row => {
  if (row.kind === 'case') {
    return t('CRM_ALERTS.CASE_RESOLVED', { date: formatDate(row.resolved_at) });
  }
  return row.released_by_name
    ? t('CRM_ALERTS.GIVEN_BACK_BY', {
        name: row.released_by_name,
        date: formatDate(row.released_at),
      })
    : t('CRM_ALERTS.GIVEN_BACK_ON_RESOLVE', {
        date: formatDate(row.released_at),
      });
};

// The case line falls back to its title, which the row already shows.
const pendingQuestion = row => {
  const line = row.pending_question || '';
  return row.kind === 'case' && line === row.title ? '' : line;
};

// A kind whose module is off for the account answers 403: it has no rows.
const isUnavailable = error => error?.response?.status === 403;

const fetchHandoffs = async () => {
  const { data } = await CrmAiAgentsAPI.getHandoffs({ status: ['released'] });
  const list = data.payload || [];
  if (!props.conversationId) return list;
  return list.filter(
    row => String(row.conversation_id) === String(props.conversationId)
  );
};

const fetchCases = async (page = 1) => {
  const params = { status: ['resolved'], page };
  if (props.conversationId) params.conversation_id = props.conversationId;
  const { data } = await SupportCasesAPI.list(params);
  return { list: data.payload || [], nextPage: data.next_page || null };
};

const fetchBudgetAlerts = async () => {
  const { data } = await CrmAiAgentsAPI.getBudgetAlerts({ status: 'released' });
  return data.payload || [];
};

const skipped = () => Promise.resolve(null);
let lastRequest = 0;

const load = async ({ quiet = false } = {}) => {
  lastRequest += 1;
  const request = lastRequest;
  if (!quiet) isLoading.value = true;
  hasError.value = false;
  const [handoffResult, caseResult, budgetResult] = await Promise.allSettled([
    wants('handoff') ? fetchHandoffs() : skipped(),
    wants('case') ? fetchCases() : skipped(),
    wantsBudget() ? fetchBudgetAlerts() : skipped(),
  ]);
  if (request !== lastRequest) return;
  const failed = [handoffResult, caseResult, budgetResult].some(
    result => result.status === 'rejected' && !isUnavailable(result.reason)
  );
  if (failed) {
    if (!quiet) hasError.value = true;
  } else {
    handoffs.value =
      handoffResult.status === 'fulfilled' ? handoffResult.value || [] : [];
    const caseValue = caseResult.status === 'fulfilled' && caseResult.value;
    cases.value = caseValue ? caseValue.list : [];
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
    const { list, nextPage } = await fetchCases(casesNextPage.value);
    if (request !== lastRequest) return;
    const known = new Set(cases.value.map(item => item.id));
    cases.value = [...cases.value, ...list.filter(row => !known.has(row.id))];
    casesNextPage.value = nextPage;
  } catch (error) {
    useAlert(t('CRM_ATTENDANCE.LOAD_ERROR'));
  } finally {
    isLoadingMore.value = false;
  }
};

watch(
  () => [props.type, props.conversationId, props.isAdmin],
  () => load(),
  { immediate: true }
);

defineExpose({ refresh: () => load({ quiet: true }) });
</script>

<template>
  <div v-if="isLoading" class="flex justify-center py-10">
    <Spinner />
  </div>
  <div
    v-else-if="hasError"
    class="flex flex-col items-center gap-3 py-10 text-center"
  >
    <p role="alert" class="mb-0 text-sm text-n-ruby-11">
      {{ t('CRM_ATTENDANCE.LOAD_ERROR') }}
    </p>
    <Button
      :label="t('CRM_ATTENDANCE.RETRY')"
      variant="faded"
      size="sm"
      type="button"
      @click="load()"
    />
  </div>
  <CrmEmptyState
    v-else-if="!rows.length"
    data-testid="attendance-empty"
    icon="i-lucide-history"
    :title="t('CRM_ATTENDANCE.EMPTY.HISTORY')"
  />
  <div v-else class="flex flex-col gap-3">
    <ul
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
    >
      <li
        v-for="row in rows"
        :key="`${row.kind}-${row.id}`"
        data-testid="attendance-history-row"
        :data-kind="row.kind"
        class="px-4 py-3"
        :class="
          row.kind === 'budget'
            ? 'flex flex-wrap items-start gap-3'
            : 'flex flex-col gap-1'
        "
      >
        <CrmBudgetAlert v-if="row.kind === 'budget'" :alert="row" disabled />
        <template v-else>
          <!-- Same first line as the card of Atendimento. -->
          <div class="flex flex-wrap items-center min-w-0 gap-x-2 gap-y-1">
            <router-link
              :to="conversationRoute(row)"
              data-testid="attendance-conversation"
              class="min-w-0 max-w-full text-sm font-medium break-words text-n-slate-12 hover:underline"
            >
              {{ row.contact_name || t('CRM_ATTENDANCE.NO_CONTACT') }}
              <span class="text-xs font-normal text-n-slate-11">
                #{{ row.conversation_id }}
              </span>
            </router-link>
            <span
              class="px-1.5 py-0.5 text-xs rounded-md bg-n-slate-3 text-n-slate-11"
            >
              {{ typeLabel(row) }}
            </span>
          </div>
          <span class="text-xs break-words text-n-slate-11">
            <template v-if="row.kind === 'handoff'">
              {{ reasonLabel(row) }}
              <template v-if="row.agent_name"> · {{ row.agent_name }}</template>
              ·
            </template>
            <template v-if="row.inbox_name">{{ row.inbox_name }} · </template>
            {{ formatDate(row.created_at) }}
          </span>
          <PendingQuestion
            v-if="pendingQuestion(row)"
            :question="pendingQuestion(row)"
            data-testid="attendance-question"
          />
          <router-link
            v-if="row.kind === 'case'"
            :to="caseRoute(row)"
            data-testid="attendance-case-title"
            class="text-sm font-medium break-words text-n-slate-12 hover:underline"
          >
            {{ row.title }}
          </router-link>
          <p
            v-else-if="row.summary"
            data-testid="attendance-handoff-summary"
            class="mb-0 text-sm break-words whitespace-pre-line text-n-slate-12"
          >
            {{ row.summary }}
          </p>
          <span
            data-testid="attendance-history-status"
            class="text-xs break-words text-n-slate-11"
          >
            {{ statusLine(row) }}
          </span>
        </template>
      </li>
    </ul>
    <div v-if="casesNextPage && wants('case')" class="flex justify-center">
      <Button
        data-testid="attendance-more-cases"
        :label="t('CRM_ALERTS.MORE_CASES')"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        :is-loading="isLoadingMore"
        @click="loadMoreCases"
      />
    </div>
  </div>
</template>
