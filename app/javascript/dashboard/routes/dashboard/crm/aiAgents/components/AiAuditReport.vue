<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmEmptyState from '../../components/CrmEmptyState.vue';
import AiAuditAgentCard from './AiAuditAgentCard.vue';
import AiAuditDayPicker from './AiAuditDayPicker.vue';
import AiAuditScore from './AiAuditScore.vue';
import { auditorSetupRoute } from '../../aiTeam/helpers';

// Auditoria da IA > Relatório do dia: the overall score, each criterion, each
// attendant (weakest first) with tips to improve, the conversations with a
// low score and the call numbers. The day is in the address (?dia=).
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();

const DAY_FORMAT = /^\d{4}-\d{2}-\d{2}$/;

const report = ref(null);
const isLoading = ref(true);
const hasError = ref(false);

const day = computed(() =>
  DAY_FORMAT.test(route.query?.dia || '') ? route.query.dia : ''
);

let lastRequest = 0;
const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await CrmAiAuditAPI.report(day.value);
    if (request !== lastRequest) return;
    report.value = data;
  } catch (error) {
    if (request === lastRequest) hasError.value = true;
  } finally {
    if (request === lastRequest) isLoading.value = false;
  }
};
watch(day, load, { immediate: true });

const openDay = value =>
  router.replace({ query: { ...route.query, dia: value || undefined } });

const totals = computed(() => report.value?.totals || {});
const isEmpty = computed(
  () =>
    !totals.value.conversations &&
    !totals.value.calls &&
    !totals.value.errors &&
    !totals.value.no_customer &&
    !totals.value.not_applicable &&
    !report.value?.agents?.length
);

const stats = computed(() => {
  const list = [
    {
      key: 'conversations',
      label: t('CRM_AI_AUDIT.REPORT.CONVERSATIONS'),
      value: totals.value.conversations || 0,
    },
  ];
  if (totals.value.calls) {
    list.push(
      {
        key: 'calls',
        label: t('CRM_AI_AUDIT.REPORT.CALLS'),
        value: totals.value.calls,
        hint: t('CRM_AI_AUDIT.REPORT.CALLS_HINT', {
          rated: totals.value.calls_rated || 0,
          none: totals.value.no_transcript || 0,
        }),
      },
      {
        key: 'missed',
        label: t('CRM_AI_AUDIT.REPORT.MISSED'),
        value: totals.value.missed_calls || 0,
        hint: t('CRM_AI_AUDIT.REPORT.MISSED_HINT', {
          n: totals.value.callbacks || 0,
        }),
      }
    );
  }
  if (totals.value.errors) {
    list.push({
      key: 'errors',
      label: t('CRM_AI_AUDIT.REPORT.ERRORS'),
      value: totals.value.errors,
      hint: t('CRM_AI_AUDIT.REPORT.ERRORS_HINT'),
    });
  }
  // Without a score, but not a failure.
  if (totals.value.no_customer) {
    list.push({
      key: 'no-customer',
      label: t('CRM_AI_AUDIT.REPORT.NO_CUSTOMER'),
      value: totals.value.no_customer,
      hint: t('CRM_AI_AUDIT.REPORT.NO_CUSTOMER_HINT'),
    });
  }
  if (totals.value.not_applicable) {
    list.push({
      key: 'not-applicable',
      label: t('CRM_AI_AUDIT.REPORT.NOT_APPLICABLE'),
      value: totals.value.not_applicable,
      hint: t('CRM_AI_AUDIT.REPORT.NOT_APPLICABLE_HINT'),
    });
  }
  return list;
});

const lowLink = row =>
  row.conversation_id
    ? accountScopedRoute('inbox_conversation', {
        conversation_id: row.conversation_id,
      })
    : null;
const lowWho = row =>
  row.agent_name ||
  (row.handled_by === 'ai'
    ? t('CRM_AI_AUDIT.AGENT.TYPE_AI')
    : t('CRM_AI_AUDIT.AGENT.NO_NAME'));
// The criteria belong to the Auditor (Equipe de IA > Agentes).
const criteriaLink = auditorSetupRoute();
</script>

<template>
  <div class="flex flex-col min-w-0 gap-4">
    <div class="flex flex-wrap items-end gap-3">
      <AiAuditDayPicker
        v-if="report"
        :days="report.days"
        :model-value="day || report.date"
        @update:model-value="openDay"
      />
      <Button
        data-testid="audit-report-refresh"
        :label="t('CRM_AI_AUDIT.REFRESH')"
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
        {{ t('CRM_AI_AUDIT.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_AI_AUDIT.RETRY')"
        variant="faded"
        size="sm"
        type="button"
        @click="load"
      />
    </div>
    <div v-else-if="isEmpty" class="flex flex-col items-center gap-2">
      <CrmEmptyState
        data-testid="audit-report-empty"
        icon="i-lucide-clipboard-check"
        :title="t('CRM_AI_AUDIT.REPORT.EMPTY')"
        :hint="t('CRM_AI_AUDIT.REPORT.EMPTY_HINT')"
      />
      <RouterLink
        :to="criteriaLink"
        class="text-sm font-medium text-n-blue-11 hover:underline"
      >
        {{ t('CRM_AI_AUDIT.REPORT.OPEN_CRITERIA') }}
      </RouterLink>
    </div>
    <template v-else>
      <section
        class="flex flex-wrap items-center gap-3 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
        data-testid="audit-overall"
      >
        <AiAuditScore :score="report.overall" large />
        <div class="flex flex-col flex-1 min-w-0 gap-0.5">
          <h2 class="mb-0 text-base font-medium text-n-slate-12">
            {{ t('CRM_AI_AUDIT.REPORT.OVERALL') }}
          </h2>
          <p class="mb-0 text-xs break-words text-n-slate-11">
            {{ t('CRM_AI_AUDIT.REPORT.OVERALL_HINT') }}
          </p>
        </div>
      </section>

      <ul
        class="grid grid-cols-1 gap-3 m-0 list-none sm:grid-cols-2 lg:grid-cols-4"
      >
        <li
          v-for="stat in stats"
          :key="stat.key"
          :data-testid="`audit-stat-${stat.key}`"
          class="flex flex-col min-w-0 gap-0.5 p-4 rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
        >
          <span class="text-xs break-words text-n-slate-11">
            {{ stat.label }}
          </span>
          <span class="text-xl font-medium tabular-nums text-n-slate-12">
            {{ stat.value }}
          </span>
          <span v-if="stat.hint" class="text-xs break-words text-n-slate-11">
            {{ stat.hint }}
          </span>
        </li>
      </ul>

      <section v-if="report.criteria.length" class="flex flex-col gap-2">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_AI_AUDIT.REPORT.BY_CRITERION') }}
        </h2>
        <ul
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <li
            v-for="row in report.criteria"
            :key="row.id"
            data-testid="audit-criterion-row"
            class="flex flex-col min-w-0 gap-1.5 px-4 py-3"
          >
            <div class="flex items-start gap-2">
              <span
                class="flex-1 min-w-0 text-sm break-words text-n-slate-12"
                >{{ row.name }}</span
              >
              <AiAuditScore :score="row.score" />
            </div>
            <div class="w-full h-1.5 rounded-full bg-n-alpha-2">
              <div
                class="h-1.5 rounded-full bg-n-brand"
                :style="{
                  width: `${Math.max(0, Math.min(10, row.score)) * 10}%`,
                }"
              />
            </div>
          </li>
        </ul>
      </section>

      <section v-if="report.agents.length" class="flex flex-col gap-2">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_AI_AUDIT.REPORT.BY_AGENT') }}
        </h2>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('CRM_AI_AUDIT.REPORT.BY_AGENT_HINT') }}
        </p>
        <ul
          class="grid grid-cols-1 gap-3 m-0 list-none lg:grid-cols-2"
          data-testid="audit-agents"
        >
          <AiAuditAgentCard
            v-for="agent in report.agents"
            :key="`${agent.type}-${agent.id}`"
            :agent="agent"
          />
        </ul>
      </section>

      <section v-if="report.low?.length" class="flex flex-col gap-2">
        <h2 class="mb-0 text-base font-medium text-n-slate-12">
          {{ t('CRM_AI_AUDIT.REPORT.LOW') }}
        </h2>
        <ul
          class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        >
          <li
            v-for="row in report.low"
            :key="row.review_id"
            data-testid="audit-low"
            class="flex flex-col min-w-0 gap-1 px-4 py-3"
          >
            <div class="flex items-start gap-2">
              <span
                class="flex-1 min-w-0 text-sm font-medium break-words text-n-slate-12"
                >{{ lowWho(row) }}</span
              >
              <AiAuditScore :score="row.score" />
            </div>
            <p
              v-if="row.summary"
              class="mb-0 text-sm break-words text-n-slate-11"
            >
              {{ row.summary }}
            </p>
            <RouterLink
              v-if="lowLink(row)"
              data-testid="audit-low-link"
              :to="lowLink(row)"
              class="self-start text-xs font-medium break-words text-n-blue-11 hover:underline"
            >
              {{
                t('CRM_AI_AUDIT.OPEN_CONVERSATION', { id: row.conversation_id })
              }}
            </RouterLink>
            <span v-else class="text-xs text-n-slate-11">
              {{ t('CRM_AI_AUDIT.AGENT.CALL_TIP') }}
            </span>
          </li>
        </ul>
      </section>
    </template>
  </div>
</template>
