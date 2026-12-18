<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiRunsAPI from 'dashboard/api/crmAiRuns';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmEmptyState from '../../components/CrmEmptyState.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import AiRunCard from '../components/AiRunCard.vue';
import AiSetupWarning from '../components/AiSetupWarning.vue';

// Agente de IA > Execuções: what the AI did with each customer message, why it
// failed and what to do. The filters live in the address, so a filtered list
// can be shared and survives going back from a conversation.
const { t } = useI18n();
const route = useRoute();
const router = useRouter();

const PERIODS = [1, 7, 30, 90];
const DEFAULT_PERIOD = 7;
const SELECT_CLASS =
  'w-full h-9 py-0 mb-0 text-sm border rounded-lg ltr:pr-6 rtl:pl-6 bg-n-alpha-black2 border-n-weak text-n-slate-12';

const runs = ref([]);
const agents = ref([]);
const nextPage = ref(null);
const isLoading = ref(true);
const isLoadingMore = ref(false);
const hasError = ref(false);

const failures = computed(() => route.query?.failures === '1');
const agentId = computed(() =>
  /^\d+$/.test(route.query?.agent || '') ? Number(route.query.agent) : ''
);
const days = computed(() => {
  const value = Number(route.query?.days);
  return PERIODS.includes(value) ? value : DEFAULT_PERIOD;
});

const periods = computed(() =>
  PERIODS.map(value => ({
    value,
    // eslint-disable-next-line @intlify/vue-i18n/no-dynamic-keys
    label: t(`CRM_AI_RUNS.FILTER.DAYS_${value}`),
  }))
);
const results = computed(() => [
  { failures: false, label: t('CRM_AI_RUNS.FILTER.ALL') },
  { failures: true, label: t('CRM_AI_RUNS.FILTER.FAILURES') },
]);

const setFilter = changes => {
  const query = { ...route.query, ...changes };
  Object.keys(query).forEach(key => {
    if (!query[key]) delete query[key];
  });
  router.replace({ query });
};

const fetchPage = async page => {
  const { data } = await CrmAiRunsAPI.list({
    failures: failures.value,
    agentId: agentId.value,
    days: days.value,
    page,
  });
  return data;
};

// Only the latest request may change the list.
let lastRequest = 0;

const load = async () => {
  lastRequest += 1;
  const request = lastRequest;
  isLoading.value = true;
  hasError.value = false;
  try {
    const data = await fetchPage(1);
    if (request !== lastRequest) return;
    runs.value = data.payload;
    nextPage.value = data.meta.next_page;
  } catch (error) {
    if (request === lastRequest) hasError.value = true;
  } finally {
    if (request === lastRequest) isLoading.value = false;
  }
};

const loadMore = async () => {
  const request = lastRequest;
  isLoadingMore.value = true;
  try {
    const data = await fetchPage(nextPage.value);
    if (request !== lastRequest) return;
    // New runs push the old ones to the next page while the list is open.
    const known = new Set(runs.value.map(run => run.id));
    runs.value = [...runs.value, ...data.payload.filter(r => !known.has(r.id))];
    nextPage.value = data.meta.next_page;
  } catch (error) {
    useAlert(t('CRM_AI_RUNS.LOAD_ERROR'));
  } finally {
    isLoadingMore.value = false;
  }
};

onMounted(async () => {
  try {
    const { data } = await CrmAiAgentsAPI.get();
    agents.value = data.payload || [];
  } catch (error) {
    // The list works without the agent filter.
    agents.value = [];
  }
});

watch([failures, agentId, days], load, { immediate: true });
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_AI_RUNS.TITLE')"
    :description="t('CRM_AI_RUNS.DESCRIPTION')"
  >
    <template #actions>
      <Button
        data-testid="ai-runs-refresh"
        :label="t('CRM_AI_RUNS.REFRESH')"
        icon="i-lucide-refresh-cw"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        :disabled="isLoading"
        @click="load"
      />
    </template>

    <AiSetupWarning />

    <div class="flex flex-wrap items-end gap-3">
      <div
        role="group"
        :aria-label="t('CRM_AI_RUNS.FILTER.LABEL')"
        class="flex flex-wrap items-center gap-2"
      >
        <Button
          v-for="option in results"
          :key="option.label"
          :data-testid="
            option.failures ? 'ai-runs-only-failures' : 'ai-runs-all'
          "
          :label="option.label"
          :variant="failures === option.failures ? 'solid' : 'faded'"
          :color="failures === option.failures ? 'blue' : 'slate'"
          :aria-pressed="failures === option.failures"
          size="sm"
          type="button"
          @click="setFilter({ failures: option.failures ? '1' : '' })"
        />
      </div>
      <label
        v-if="agents.length > 1 || agentId"
        class="flex flex-col w-full min-w-0 gap-1 text-xs sm:w-56 text-n-slate-11"
      >
        {{ t('CRM_AI_RUNS.FILTER.AGENT') }}
        <select
          data-testid="ai-runs-agent"
          :value="agentId"
          :class="SELECT_CLASS"
          @change="setFilter({ agent: $event.target.value })"
        >
          <option value="">{{ t('CRM_AI_RUNS.FILTER.ALL_AGENTS') }}</option>
          <option v-for="agent in agents" :key="agent.id" :value="agent.id">
            {{ agent.name }}
          </option>
        </select>
      </label>
      <label
        class="flex flex-col w-full min-w-0 gap-1 text-xs sm:w-44 text-n-slate-11"
      >
        {{ t('CRM_AI_RUNS.FILTER.PERIOD') }}
        <select
          data-testid="ai-runs-period"
          :value="days"
          :class="SELECT_CLASS"
          @change="setFilter({ days: $event.target.value })"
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
    </div>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_AI_RUNS.LOAD_ERROR') }}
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
      v-else-if="!runs.length"
      data-testid="ai-runs-empty"
      icon="i-lucide-list-checks"
      :title="
        failures ? t('CRM_AI_RUNS.EMPTY_FAILURES') : t('CRM_AI_RUNS.EMPTY')
      "
      :hint="failures ? '' : t('CRM_AI_RUNS.EMPTY_HINT')"
    />
    <template v-else>
      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      >
        <AiRunCard v-for="run in runs" :key="run.id" :run="run" />
      </ul>
      <Button
        v-if="nextPage"
        data-testid="ai-runs-more"
        :label="t('CRM_AI_RUNS.LOAD_MORE')"
        class="self-center"
        variant="faded"
        color="slate"
        size="sm"
        type="button"
        :is-loading="isLoadingMore"
        :disabled="isLoadingMore"
        @click="loadMore"
      />
    </template>
  </CrmPageLayout>
</template>
