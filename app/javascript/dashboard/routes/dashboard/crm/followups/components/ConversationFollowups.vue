<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';
import { formatDateTime } from '../../funnels/helpers/time';
import { isActiveRun } from '../helpers/runs';

// "Follow-ups" section of the conversation sidebar: the flows running for this
// conversation (with a cancel button) and starting an active flow by hand.
const props = defineProps({
  // Display id of the conversation, as in the address of the page.
  conversationId: { type: [Number, String], required: true },
});

const { t, locale } = useI18n();

const runs = ref([]);
const flows = ref([]);
const isLoading = ref(false);
const hasLoaded = ref(false);
const hasError = ref(false);
const cancellingId = ref(null);
const isStarting = ref(false);
const newFlowId = ref('');
let loadCount = 0;

const activeRuns = computed(() => runs.value.filter(isActiveRun));

// A flow runs only once at a time in the same conversation.
const flowOptions = computed(() => {
  const running = new Set(activeRuns.value.map(run => run.flow_id));
  return flows.value
    .filter(flow => !running.has(flow.id))
    .map(flow => ({ value: flow.id, label: flow.name }));
});

const stepText = run =>
  run.current_step_type
    ? t(`CRM_FOLLOWUPS.STEP_TYPES.${run.current_step_type}`)
    : t('CRM_FOLLOWUPS.PANEL.STARTING');

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  try {
    const { data } = await CrmFollowupsAPI.getConversationRuns(
      props.conversationId
    );
    if (current !== loadCount) return;
    runs.value = data.payload || [];
    flows.value = data.flows || [];
    hasError.value = false;
    hasLoaded.value = true;
  } catch (error) {
    if (current !== loadCount) return;
    hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const cancelRun = async run => {
  cancellingId.value = run.id;
  try {
    await CrmFollowupsAPI.cancelConversationRun(props.conversationId, run.id);
    useAlert(t('CRM_FOLLOWUPS.PANEL.CANCELLED'));
    await load();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FOLLOWUPS.GENERIC_ERROR')));
  } finally {
    cancellingId.value = null;
  }
};

const startFlow = async () => {
  if (!newFlowId.value) return;
  isStarting.value = true;
  try {
    await CrmFollowupsAPI.startConversationRun(
      props.conversationId,
      Number(newFlowId.value)
    );
    newFlowId.value = '';
    useAlert(t('CRM_FOLLOWUPS.PANEL.STARTED'));
    await load();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FOLLOWUPS.GENERIC_ERROR')));
  } finally {
    isStarting.value = false;
  }
};

watch(
  () => props.conversationId,
  () => {
    runs.value = [];
    flows.value = [];
    hasLoaded.value = false;
    hasError.value = false;
    newFlowId.value = '';
    load();
  },
  { immediate: true }
);
</script>

<template>
  <section
    class="flex flex-col gap-2"
    aria-labelledby="crm-conversation-followups-title"
    data-test="conversation-followups"
  >
    <header class="flex items-center gap-2">
      <Icon icon="i-lucide-workflow" class="size-4 text-n-slate-11" />
      <h3
        id="crm-conversation-followups-title"
        class="mb-0 text-sm font-medium text-n-slate-12"
      >
        {{ t('CRM_FOLLOWUPS.PANEL.TITLE') }}
      </h3>
      <span
        v-if="hasLoaded"
        class="inline-flex items-center justify-center h-5 px-1.5 rounded-full min-w-5 bg-n-alpha-2 text-xs tabular-nums text-n-slate-11"
        data-test="followups-count"
      >
        {{ activeRuns.length }}
      </span>
      <Spinner
        v-if="isLoading && hasLoaded"
        :size="14"
        class="ms-auto text-n-slate-10"
      />
    </header>

    <div v-if="!hasLoaded && isLoading" class="flex justify-center py-1">
      <Spinner :size="16" class="text-n-slate-11" />
    </div>
    <div v-else-if="hasError && !hasLoaded" class="flex flex-col gap-2">
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_FOLLOWUPS.PANEL.LOAD_ERROR') }}
      </p>
      <div>
        <Button
          :label="t('CRM_FOLLOWUPS.RETRY')"
          size="xs"
          color="slate"
          variant="faded"
          type="button"
          @click="load"
        />
      </div>
    </div>
    <template v-else-if="hasLoaded">
      <p
        v-if="!activeRuns.length && flows.length"
        class="mb-0 text-xs text-n-slate-11"
        data-test="no-runs"
      >
        {{ t('CRM_FOLLOWUPS.PANEL.EMPTY') }}
      </p>
      <ul v-else class="flex flex-col gap-3 m-0 list-none">
        <li
          v-for="run in activeRuns"
          :key="run.id"
          class="flex items-start gap-2"
          data-test="active-run"
        >
          <div class="flex flex-col flex-1 min-w-0 gap-0.5">
            <span class="text-sm truncate text-n-slate-12">
              {{ run.flow_name }}
            </span>
            <span class="text-xs text-n-slate-11">
              {{
                t('CRM_FOLLOWUPS.PANEL.CURRENT_STEP', { step: stepText(run) })
              }}
            </span>
            <span v-if="run.wake_at" class="text-xs text-n-amber-11">
              {{
                t('CRM_FOLLOWUPS.PANEL.NEXT_ACTION', {
                  time: formatDateTime(locale, run.wake_at),
                })
              }}
            </span>
          </div>
          <Button
            :label="t('CRM_FOLLOWUPS.PANEL.CANCEL_RUN')"
            size="xs"
            color="slate"
            variant="faded"
            type="button"
            :is-loading="cancellingId === run.id"
            :disabled="cancellingId === run.id"
            data-test="cancel-run"
            @click="cancelRun(run)"
          />
        </li>
      </ul>

      <p
        v-if="!flows.length"
        class="mb-0 text-xs text-n-slate-11"
        data-test="no-flows"
      >
        {{ t('CRM_FOLLOWUPS.PANEL.NO_FLOWS') }}
      </p>
      <form
        v-else-if="flowOptions.length"
        class="flex flex-col gap-2"
        @submit.prevent="startFlow"
      >
        <label class="flex flex-col gap-1">
          <span class="text-xs font-medium text-n-slate-11">
            {{ t('CRM_FOLLOWUPS.PANEL.FLOW_LABEL') }}
          </span>
          <span class="flex items-center gap-2">
            <Select
              v-model="newFlowId"
              class="flex-1 min-w-0 [&>select]:w-full"
              :options="flowOptions"
              :placeholder="t('CRM_FOLLOWUPS.SELECT_PLACEHOLDER')"
              :disabled="isStarting"
              data-test="flow-select"
            />
            <Button
              :label="t('CRM_FOLLOWUPS.PANEL.START_SHORT')"
              icon="i-lucide-play"
              size="xs"
              type="submit"
              class="flex-shrink-0"
              :is-loading="isStarting"
              :disabled="isStarting || !newFlowId"
              data-test="start-run"
            />
          </span>
        </label>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('CRM_FOLLOWUPS.PANEL.START_HINT') }}
        </p>
      </form>
    </template>
  </section>
</template>
