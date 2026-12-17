<script setup>
import { computed, onMounted, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmFollowupsAPI from 'dashboard/api/crmFollowups';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmLeadSourcesAPI from 'dashboard/api/crmLeadSources';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import SidePanel from 'dashboard/components-next/side-panel/SidePanel.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TabBar from 'dashboard/components-next/tabbar/TabBar.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import FlowRuns from '../components/FlowRuns.vue';
import StepEditor from '../components/StepEditor.vue';
import StepSequence from '../components/StepSequence.vue';
import TriggerCard from '../components/TriggerCard.vue';
import TriggerEditor from '../components/TriggerEditor.vue';
import { useFollowupBuilder } from '../composables/useFollowupBuilder';
import { LIMITS, ROUTES } from '../helpers/constants';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';

// Builder of one follow-up (administrators): name, trigger card on top and the
// steps below, drawn as a vertical flow. Clicking a card opens its settings on
// the side. Flows are born off; turning one on asks for confirmation because
// it sends messages to customers.
const { t } = useI18n();
const router = useRouter();
const store = useStore();
const { route, accountScopedRoute } = useAccount();
const builder = useFollowupBuilder();

const agents = useMapGetter('agents/getAgents');
const teams = useMapGetter('teams/getTeams');
const labels = useMapGetter('labels/getLabels');
const inboxes = useMapGetter('inboxes/getInboxes');

const flow = ref(null);
const funnels = ref([]);
const leadSources = ref([]);
const form = reactive({
  name: '',
  description: '',
  trigger_type: '',
  trigger_config: {},
  stop_on_reply: true,
});
const savedSnapshot = ref('');
const isLoading = ref(true);
const hasError = ref(false);
const isMissing = ref(false);
const isSaving = ref(false);
const saveError = ref('');
const fieldErrors = ref({});
const activeTab = ref(0);
const panelMode = ref(null);
const panelRef = ref(null);
const confirmDialog = ref(null);
const confirmMode = ref(null);
let loadCount = 0;

const isNew = computed(() => route.name === ROUTES.NEW);
const flowId = computed(() => Number(route.params.flowId) || null);
const isActive = computed(() => Boolean(flow.value?.active));

builder.lookups.agents = agents;
builder.lookups.teams = teams;
builder.lookups.labels = labels;
builder.lookups.funnels = funnels;

const snapshot = () =>
  JSON.stringify({ form: { ...form }, steps: builder.steps.value });
const hasChanges = computed(() => snapshot() !== savedSnapshot.value);

const fillForm = data => {
  form.name = data?.name || '';
  form.description = data?.description || '';
  form.trigger_type = data?.trigger_type || '';
  form.trigger_config = { ...(data?.trigger_config || {}) };
  form.stop_on_reply = data ? Boolean(data.stop_on_reply) : true;
  builder.load(data?.steps || []);
  savedSnapshot.value = snapshot();
};

const resetErrors = () => {
  saveError.value = '';
  fieldErrors.value = {};
  builder.stepErrors.value = [];
};

const loadLookups = async () => {
  const [funnelsResult, sourcesResult, aiResult] = await Promise.allSettled([
    CrmFunnelsAPI.get(),
    CrmLeadSourcesAPI.get(),
    CrmAiAPI.getSettings(),
  ]);
  if (funnelsResult.status === 'fulfilled') {
    funnels.value = funnelsResult.value.data.payload || [];
  }
  if (sourcesResult.status === 'fulfilled') {
    leadSources.value = sourcesResult.value.data.payload || [];
  }
  if (aiResult.status === 'fulfilled') {
    builder.lookups.aiBlockedReason.value =
      aiResult.value.data.blocked_reason || null;
  }
};

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  hasError.value = false;
  isMissing.value = false;
  resetErrors();
  try {
    const response = isNew.value
      ? null
      : await CrmFollowupsAPI.show(flowId.value);
    if (current !== loadCount) return;
    flow.value = response ? response.data : null;
    fillForm(flow.value);
  } catch (error) {
    if (current !== loadCount) return;
    flow.value = null;
    if (error?.response?.status === 404) isMissing.value = true;
    else hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

// Errors per field ("name", "trigger_config", "steps") from the API.
const errorText = (...keys) =>
  keys
    .flatMap(key => fieldErrors.value[key] || [])
    .filter(Boolean)
    .join(' ');
const nameError = computed(() => errorText('name'));
const descriptionError = computed(() => errorText('description'));
const triggerError = computed(() =>
  errorText('trigger_type', 'trigger_config')
);
// Problems of the whole flow (not tied to one step).
const flowProblems = computed(() => {
  const stepMessages = builder.stepErrors.value
    .filter(error => error.step_id)
    .map(error => error.message);
  const general = builder.errors.value.flow || [];
  const steps = [
    ...(fieldErrors.value.steps || []),
    ...(fieldErrors.value.active || []),
  ].filter(message => !stepMessages.includes(message));
  return [...new Set([...general, ...steps])];
});

const payload = extra => ({
  name: form.name,
  description: form.description,
  trigger_type: form.trigger_type,
  trigger_config: form.trigger_config,
  stop_on_reply: form.stop_on_reply,
  steps: builder.steps.value,
  ...extra,
});

const save = async (extra = {}) => {
  isSaving.value = true;
  resetErrors();
  try {
    const { data } = isNew.value
      ? await CrmFollowupsAPI.create(payload(extra))
      : await CrmFollowupsAPI.update(flowId.value, payload(extra));
    flow.value = data;
    fillForm(data);
    useAlert(
      t(extra.active ? 'CRM_FOLLOWUPS.ACTIVATED' : 'CRM_FOLLOWUPS.SAVED')
    );
    if (isNew.value) {
      router.replace(accountScopedRoute(ROUTES.BUILDER, { flowId: data.id }));
    }
    return true;
  } catch (error) {
    const data = error?.response?.data || {};
    fieldErrors.value = data.field_errors || {};
    builder.stepErrors.value = data.step_errors || [];
    const hasFieldErrors =
      Object.keys(fieldErrors.value).length || builder.stepErrors.value.length;
    saveError.value = hasFieldErrors
      ? t('CRM_FOLLOWUPS.BUILDER.FIX_ERRORS')
      : apiErrorMessage(error, t('CRM_FOLLOWUPS.GENERIC_ERROR'));
    return false;
  } finally {
    isSaving.value = false;
  }
};

const deactivate = async () => {
  isSaving.value = true;
  try {
    const { data } = await CrmFollowupsAPI.update(flowId.value, {
      active: false,
    });
    flow.value = { ...flow.value, ...data };
    useAlert(t('CRM_FOLLOWUPS.DEACTIVATED'));
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FOLLOWUPS.GENERIC_ERROR')));
  } finally {
    isSaving.value = false;
  }
};

// Saving an active flow or turning it on changes what customers receive, so
// both ask first. Turning off cancels the runs in progress, so it asks too.
const askConfirm = mode => {
  confirmMode.value = mode;
  confirmDialog.value?.open();
};

const onSave = () => {
  if (isActive.value) askConfirm('save_active');
  else save();
};

const onConfirm = async () => {
  const mode = confirmMode.value;
  confirmDialog.value?.close();
  if (mode === 'deactivate') await deactivate();
  else await save(mode === 'activate' ? { active: true } : {});
};

const confirmTexts = computed(() => {
  const mode = confirmMode.value || 'activate';
  const key = `CRM_FOLLOWUPS.CONFIRM.${mode.toUpperCase()}`;
  return {
    title: t(`${key}.TITLE`),
    description: t(`${key}.DESCRIPTION`),
    confirm: t(`${key}.CONFIRM`),
  };
});

// Side panel ----------------------------------------------------------------

const openTrigger = () => {
  builder.select(null);
  panelMode.value = 'trigger';
  panelRef.value?.open();
};

const closePanel = () => panelRef.value?.close();

const onPanelClose = () => {
  panelMode.value = null;
  builder.select(null);
};

watch(
  () => builder.selectedId.value,
  id => {
    if (id) {
      panelMode.value = 'step';
      panelRef.value?.open();
    } else if (panelMode.value === 'step') {
      closePanel();
    }
  }
);

const panelTitle = computed(() => {
  if (panelMode.value === 'trigger') return t('CRM_FOLLOWUPS.TRIGGER.TITLE');
  const step = builder.selectedStep.value;
  return step ? t(`CRM_FOLLOWUPS.STEP_TYPES.${step.type}`) : '';
});

const deleteSelected = () => {
  const id = builder.selectedId.value;
  if (id) builder.remove(id);
};

const tabs = computed(() => [
  { label: t('CRM_FOLLOWUPS.BUILDER.TAB_FLOW') },
  { label: t('CRM_FOLLOWUPS.BUILDER.TAB_RUNS') },
]);
const onTab = tab => {
  activeTab.value = tabs.value.findIndex(item => item.label === tab.label);
};

const goToList = () => router.push(accountScopedRoute(ROUTES.INDEX));

onMounted(() => {
  store.dispatch('agents/get');
  store.dispatch('labels/get');
  store.dispatch('teams/get');
  loadLookups();
});

watch(
  () => [route.name, flowId.value],
  ([, id], previous) => {
    // A new flow that was just saved keeps its screen (no reload).
    if (previous && previous[0] === ROUTES.NEW && id === flow.value?.id) {
      return;
    }
    activeTab.value = 0;
    load();
  },
  { immediate: true }
);
</script>

<template>
  <main class="flex flex-col flex-1 h-full min-w-0 overflow-hidden">
    <header
      class="flex flex-wrap items-center gap-3 px-6 py-3 border-b border-n-weak"
    >
      <Button
        :label="t('CRM_FOLLOWUPS.BACK')"
        icon="i-lucide-arrow-left"
        size="sm"
        color="slate"
        variant="ghost"
        type="button"
        @click="goToList"
      />
      <h1 class="min-w-0 mb-0 text-lg font-medium truncate text-n-slate-12">
        {{
          isNew
            ? t('CRM_FOLLOWUPS.BUILDER.NEW_TITLE')
            : flow?.name || t('CRM_FOLLOWUPS.BUILDER.EDIT_TITLE')
        }}
      </h1>
      <span
        v-if="flow"
        class="px-2 py-0.5 text-xs rounded-full"
        :class="
          isActive
            ? 'bg-n-teal-3 text-n-teal-11'
            : 'bg-n-alpha-2 text-n-slate-11'
        "
        data-test="flow-status"
      >
        {{ isActive ? t('CRM_FOLLOWUPS.ON') : t('CRM_FOLLOWUPS.OFF') }}
      </span>
      <div
        v-if="!isLoading && !hasError && !isMissing"
        class="flex flex-wrap items-center gap-2 ms-auto"
      >
        <span v-if="hasChanges" class="text-xs text-n-amber-11">
          {{ t('CRM_FOLLOWUPS.BUILDER.UNSAVED') }}
        </span>
        <Button
          :label="t('CRM_FOLLOWUPS.BUILDER.SAVE')"
          icon="i-lucide-save"
          size="sm"
          :color="isActive ? 'blue' : 'slate'"
          :variant="isActive ? 'solid' : 'faded'"
          type="button"
          :is-loading="isSaving"
          :disabled="isSaving"
          data-test="save-flow"
          @click="onSave"
        />
        <Button
          v-if="!isActive"
          :label="t('CRM_FOLLOWUPS.BUILDER.ACTIVATE')"
          icon="i-lucide-play"
          size="sm"
          type="button"
          :disabled="isSaving"
          data-test="activate-flow"
          @click="askConfirm('activate')"
        />
        <Button
          v-else
          :label="t('CRM_FOLLOWUPS.BUILDER.DEACTIVATE')"
          icon="i-lucide-pause"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          :disabled="isSaving"
          data-test="deactivate-flow"
          @click="askConfirm('deactivate')"
        />
      </div>
    </header>

    <div v-if="isLoading" class="flex justify-center py-10">
      <Spinner />
    </div>
    <div
      v-else-if="hasError"
      class="flex flex-col items-center gap-3 py-10 text-center"
    >
      <p role="alert" class="mb-0 text-sm text-n-ruby-11">
        {{ t('CRM_FOLLOWUPS.BUILDER.LOAD_ERROR') }}
      </p>
      <Button
        :label="t('CRM_FOLLOWUPS.RETRY')"
        size="sm"
        color="slate"
        variant="faded"
        type="button"
        @click="load"
      />
    </div>
    <p
      v-else-if="isMissing"
      class="py-10 mb-0 text-sm text-center text-n-slate-11"
    >
      {{ t('CRM_FOLLOWUPS.BUILDER.NOT_FOUND') }}
    </p>
    <div v-else class="flex flex-col flex-1 min-h-0 overflow-auto">
      <div class="flex flex-col w-full max-w-3xl gap-4 px-6 pt-5 mx-auto">
        <TabBar
          v-if="flow"
          :tabs="tabs"
          :initial-active-tab="activeTab"
          @tab-changed="onTab"
        />
        <p
          v-if="saveError"
          role="alert"
          class="p-3 mb-0 text-sm border rounded-lg border-n-ruby-8 text-n-ruby-11"
          data-test="save-error"
        >
          {{ saveError }}
        </p>
      </div>

      <div
        v-if="activeTab === 1 && flow"
        class="w-full max-w-3xl px-6 py-5 mx-auto"
      >
        <FlowRuns :flow-id="flow.id" />
      </div>

      <template v-else>
        <div class="flex flex-col w-full max-w-3xl gap-4 px-6 py-4 mx-auto">
          <Input
            v-model="form.name"
            :label="t('CRM_FOLLOWUPS.BUILDER.NAME')"
            :placeholder="t('CRM_FOLLOWUPS.BUILDER.NAME_PLACEHOLDER')"
            :message="nameError"
            :message-type="nameError ? 'error' : 'info'"
            :maxlength="LIMITS.NAME_MAX"
            data-field="name"
          />
          <TextArea
            v-model="form.description"
            :label="t('CRM_FOLLOWUPS.BUILDER.DESCRIPTION')"
            :placeholder="t('CRM_FOLLOWUPS.BUILDER.DESCRIPTION_PLACEHOLDER')"
            :max-length="LIMITS.DESCRIPTION_MAX"
            :message="descriptionError"
            :message-type="descriptionError ? 'error' : 'info'"
            auto-height
            min-height="3rem"
          />
          <ul
            v-if="flowProblems.length"
            role="alert"
            class="flex flex-col gap-1 p-3 m-0 text-sm list-none border rounded-lg border-n-ruby-8 text-n-ruby-11"
            data-test="flow-problems"
          >
            <li v-for="problem in flowProblems" :key="problem">
              {{ problem }}
            </li>
          </ul>
        </div>
        <div class="flex flex-col items-center min-w-max px-6 pb-16">
          <TriggerCard
            :trigger-type="form.trigger_type"
            :trigger-config="form.trigger_config"
            :stop-on-reply="form.stop_on_reply"
            :funnels="funnels"
            :lead-sources="leadSources"
            :error="triggerError"
            :is-selected="panelMode === 'trigger'"
            @edit="openTrigger"
          />
          <StepSequence :steps="builder.steps.value" :depth="1" />
          <p
            v-if="!builder.steps.value.length"
            class="max-w-xs mt-3 mb-0 text-sm text-center text-n-slate-11"
          >
            {{ t('CRM_FOLLOWUPS.BUILDER.EMPTY_FLOW') }}
          </p>
        </div>
      </template>
    </div>

    <SidePanel
      ref="panelRef"
      :title="panelTitle"
      width="lg"
      @close="onPanelClose"
    >
      <TriggerEditor
        v-if="panelMode === 'trigger'"
        v-model:trigger-type="form.trigger_type"
        v-model:trigger-config="form.trigger_config"
        v-model:stop-on-reply="form.stop_on_reply"
        :funnels="funnels"
        :inboxes="inboxes"
        :lead-sources="leadSources"
        :error="triggerError"
      />
      <StepEditor v-else-if="panelMode === 'step'" />
      <template #footer>
        <div class="flex items-center justify-between gap-2">
          <Button
            v-if="panelMode === 'step'"
            :label="t('CRM_FOLLOWUPS.BUILDER.DELETE_STEP')"
            icon="i-lucide-trash-2"
            size="sm"
            color="slate"
            variant="ghost"
            type="button"
            @click="deleteSelected"
          />
          <Button
            :label="t('CRM_FOLLOWUPS.BUILDER.DONE')"
            size="sm"
            type="button"
            class="ms-auto"
            @click="closePanel"
          />
        </div>
      </template>
    </SidePanel>

    <Dialog
      ref="confirmDialog"
      :title="confirmTexts.title"
      :description="confirmTexts.description"
      :confirm-button-label="confirmTexts.confirm"
      :cancel-button-label="t('CRM_FOLLOWUPS.CANCEL')"
      @confirm="onConfirm"
    />
  </main>
</template>
