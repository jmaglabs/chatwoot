<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import PaginationFooter from 'dashboard/components-next/pagination/PaginationFooter.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import CrmEmptyState from '../../components/CrmEmptyState.vue';
import CrmPageLayout from '../../components/CrmPageLayout.vue';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';
import FollowupTabs from '../components/FollowupTabs.vue';
import NextStep from '../components/NextStep.vue';
import RunActions from '../components/RunActions.vue';
import { QUEUE_SITUATIONS, ROUTES } from '../helpers/constants';
import { TONE_CLASSES, runSituation } from '../helpers/runs';

// Queue: every follow-up in progress, soonest first, with pause, resume and
// cancel. Agents see the conversations of their inboxes only (server rule).
const SEARCH_DELAY = 400;
const SITUATION_TONES = {
  scheduled: 'success',
  awaiting_reply: 'pending',
  paused: 'neutral',
};

const { t } = useI18n();
const { isAdmin } = useAdmin();
const { accountScopedRoute } = useAccount();

const runs = ref([]);
const flows = ref([]);
const meta = ref({ count: 0, current_page: 1, per_page: 25 });
const query = ref('');
const flowId = ref('');
const situation = ref('');
const isLoading = ref(true);
const hasLoaded = ref(false);
const hasError = ref(false);
const busyIds = ref([]);
const runToCancel = ref(null);
const cancelDialog = ref(null);
let loadCount = 0;

const hasFilters = computed(() =>
  Boolean(query.value.trim() || flowId.value || situation.value)
);

const flowOptions = computed(() => [
  { value: '', label: t('CRM_FOLLOWUPS.QUEUE.ALL_FLOWS') },
  ...flows.value.map(flow => ({ value: flow.id, label: flow.name })),
]);

const situationOptions = computed(() => [
  { value: '', label: t('CRM_FOLLOWUPS.QUEUE.ALL_SITUATIONS') },
  ...QUEUE_SITUATIONS.map(value => ({
    value,
    label: t(`CRM_FOLLOWUPS.SITUATIONS.${value}`),
  })),
]);

// The chosen flow stays in the filter after its last follow-up ended.
const keepChosenFlow = list => {
  const chosen = flows.value.find(flow => flow.id === flowId.value);
  if (!chosen || list.some(flow => flow.id === chosen.id)) return list;
  return [...list, chosen];
};

const load = async (page = meta.value.current_page) => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  hasError.value = false;
  const params = { page };
  if (query.value.trim()) params.q = query.value.trim();
  if (flowId.value) params.flow_id = flowId.value;
  if (situation.value) params.situation = situation.value;
  try {
    const { data } = await CrmFollowupsAPI.getQueue(params);
    if (current !== loadCount) return;
    runs.value = data.payload || [];
    flows.value = keepChosenFlow(data.flows || []);
    meta.value = data.meta;
    hasLoaded.value = true;
  } catch (error) {
    if (current === loadCount) hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const search = useDebounceFn(() => load(1), SEARCH_DELAY);

const onSearch = value => {
  query.value = value;
  search();
};

const onFlow = value => {
  flowId.value = value;
  load(1);
};

const onSituation = value => {
  situation.value = value;
  load(1);
};

const DONE_TEXTS = {
  pause: 'CRM_FOLLOWUPS.RUN_ACTIONS.PAUSED',
  resume: 'CRM_FOLLOWUPS.RUN_ACTIONS.RESUMED',
  cancel: 'CRM_FOLLOWUPS.RUN_ACTIONS.CANCELLED',
};

// The run may have ended or changed meanwhile: the list is read again also
// after a refusal.
const change = async (run, action) => {
  busyIds.value = [...busyIds.value, run.id];
  try {
    await CrmFollowupsAPI.changeQueueRun(run.id, action);
    useAlert(t(DONE_TEXTS[action]));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FOLLOWUPS.GENERIC_ERROR')));
  }
  await load();
  busyIds.value = busyIds.value.filter(id => id !== run.id);
};

const contactName = run =>
  run?.conversation?.contact_name ||
  t('CRM_FOLLOWUPS.RUNS.CONVERSATION', {
    id: run?.conversation?.display_id,
  });

const onAction = (run, action) => {
  if (action !== 'cancel') {
    change(run, action);
    return;
  }
  runToCancel.value = run;
  cancelDialog.value?.open();
};

const confirmCancel = () => {
  cancelDialog.value?.close();
  if (runToCancel.value) change(runToCancel.value, 'cancel');
};

const stepText = run =>
  run.current_step_type
    ? t(`CRM_FOLLOWUPS.STEP_TYPES.${run.current_step_type}`)
    : t('CRM_FOLLOWUPS.PANEL.STARTING');

onMounted(() => load(1));
</script>

<template>
  <CrmPageLayout
    :title="t('CRM_FOLLOWUPS.QUEUE.TITLE')"
    :description="t('CRM_FOLLOWUPS.QUEUE.DESCRIPTION')"
  >
    <template v-if="isAdmin" #tabs>
      <FollowupTabs :current="ROUTES.QUEUE" />
    </template>
    <template #actions>
      <Button
        :label="t('CRM_FOLLOWUPS.RUNS.RELOAD')"
        icon="i-lucide-refresh-cw"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        :disabled="isLoading"
        data-test="reload"
        @click="load()"
      />
    </template>

    <div class="flex flex-col gap-2 mb-4 sm:flex-row sm:items-center">
      <div class="w-full sm:flex-1" data-test="search">
        <Input
          :model-value="query"
          type="search"
          :placeholder="t('CRM_FOLLOWUPS.QUEUE.SEARCH')"
          :aria-label="t('CRM_FOLLOWUPS.QUEUE.SEARCH')"
          @update:model-value="onSearch"
        />
      </div>
      <Select
        :model-value="flowId"
        class="!w-full sm:!w-52 [&>select]:w-full [&>select]:truncate"
        :options="flowOptions"
        :aria-label="t('CRM_FOLLOWUPS.QUEUE.FLOW_FILTER')"
        data-test="flow-filter"
        @update:model-value="onFlow"
      />
      <Select
        :model-value="situation"
        class="!w-full sm:!w-52 [&>select]:w-full [&>select]:truncate"
        :options="situationOptions"
        :aria-label="t('CRM_FOLLOWUPS.QUEUE.SITUATION_FILTER')"
        data-test="situation-filter"
        @update:model-value="onSituation"
      />
    </div>

    <div v-if="isLoading && !hasLoaded" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_FOLLOWUPS.LIST.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_FOLLOWUPS.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="load()"
      />
    </div>
    <CrmEmptyState
      v-else-if="!runs.length"
      icon="i-lucide-workflow"
      :title="
        hasFilters
          ? t('CRM_FOLLOWUPS.QUEUE.NO_RESULTS')
          : t('CRM_FOLLOWUPS.QUEUE.EMPTY')
      "
      data-test="empty"
    />
    <template v-else>
      <ul
        class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
        :class="{ 'opacity-60': isLoading }"
        :aria-busy="isLoading"
      >
        <li
          v-for="run in runs"
          :key="run.id"
          class="flex flex-col gap-3 px-4 py-3 md:flex-row md:items-center"
          data-test="queue-run"
        >
          <div class="flex flex-col min-w-0 gap-0.5 md:w-64 md:shrink-0">
            <span class="flex flex-wrap items-center gap-x-2 gap-y-1">
              <RouterLink
                :to="
                  accountScopedRoute('inbox_conversation', {
                    conversation_id: run.conversation.display_id,
                  })
                "
                class="min-w-0 text-sm font-medium break-words text-n-slate-12 hover:underline"
              >
                {{ contactName(run) }}
              </RouterLink>
              <span
                class="px-2 py-0.5 text-xs rounded-full whitespace-nowrap"
                :class="TONE_CLASSES[SITUATION_TONES[runSituation(run)]]"
                data-test="situation"
              >
                {{ t(`CRM_FOLLOWUPS.SITUATIONS.${runSituation(run)}`) }}
              </span>
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{ run.flow_name }}
            </span>
            <span class="text-xs break-words text-n-slate-11">
              {{ run.conversation.inbox_name }}
            </span>
          </div>
          <div class="flex flex-col flex-1 min-w-0 gap-0.5">
            <span class="text-xs break-words text-n-slate-11">
              {{
                t('CRM_FOLLOWUPS.PANEL.CURRENT_STEP', { step: stepText(run) })
              }}
            </span>
            <NextStep :run="run" />
          </div>
          <RunActions
            class="md:shrink-0"
            :run="run"
            :is-busy="busyIds.includes(run.id)"
            @change="action => onAction(run, action)"
          />
        </li>
      </ul>
      <PaginationFooter
        v-if="meta.count > meta.per_page"
        class="relative mt-4 !px-0 sm:!px-6"
        :current-page="meta.current_page"
        :total-items="meta.count"
        :items-per-page="meta.per_page"
        data-test="pagination"
        @update:current-page="load"
      />
    </template>

    <Dialog
      ref="cancelDialog"
      type="alert"
      :title="t('CRM_FOLLOWUPS.QUEUE.CONFIRM_CANCEL.TITLE')"
      :description="
        t('CRM_FOLLOWUPS.QUEUE.CONFIRM_CANCEL.DESCRIPTION', {
          flow: runToCancel?.flow_name || '',
          contact: runToCancel ? contactName(runToCancel) : '',
        })
      "
      :confirm-button-label="t('CRM_FOLLOWUPS.QUEUE.CONFIRM_CANCEL.CONFIRM')"
      :cancel-button-label="t('CRM_FOLLOWUPS.QUEUE.CONFIRM_CANCEL.KEEP')"
      @confirm="confirmCancel"
    />
  </CrmPageLayout>
</template>
