<script setup>
import { computed, onMounted, reactive, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useLocalStorage } from '@vueuse/core';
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
import StepCard from '../components/StepCard.vue';
import StepEditor from '../components/StepEditor.vue';
import TriggerCard from '../components/TriggerCard.vue';
import TriggerEditor from '../components/TriggerEditor.vue';
import FollowupCanvas from '../components/canvas/FollowupCanvas.vue';
import FlowAddMenu from '../../flowBoard/FlowAddMenu.vue';
import FlowDock from '../../flowBoard/FlowDock.vue';
import FlowViewSwitch from '../../flowBoard/FlowViewSwitch.vue';
import { useFollowupBuilder } from '../composables/useFollowupBuilder';
import { useTriggerText } from '../composables/useTriggerText';
import { START_NODE } from '../../flowBoard/layout';
import { LIMITS, ROUTES, STEP_ICONS, STEP_TYPES } from '../helpers/constants';
import { apiErrorMessage } from '../../funnels/composables/useFunnelBoard';

// Builder of one follow-up (administrators). The steps show on a board, linked
// by lines from each exit to the next step, or as a numbered list (better on a
// phone). The first box has the name and when it starts; clicking any box opens
// its settings beside it. Flows are born off; turning one on asks for confirmation because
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
// "canvas" (board) or "list"; the phone starts on the list.
const view = useLocalStorage(
  'crm-followup-editor-view',
  window.innerWidth >= 768 ? 'canvas' : 'list'
);
// The open form, "start" or "step": docked beside the board, or on the side
// panel over the list.
const formMode = ref(null);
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
  JSON.stringify({ form: { ...form }, steps: builder.flow.value });
const hasChanges = computed(() => snapshot() !== savedSnapshot.value);

const fillForm = data => {
  form.name = data?.name || '';
  form.description = data?.description || '';
  form.trigger_type = data?.trigger_type || '';
  form.trigger_config = { ...(data?.trigger_config || {}) };
  form.stop_on_reply = data ? Boolean(data.stop_on_reply) : true;
  builder.load(data?.steps);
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
    // A new one starts by its name and what starts it.
    if (isNew.value && view.value === 'canvas') formMode.value = 'start';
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
const startProblems = computed(() =>
  [nameError.value, descriptionError.value, triggerError.value].filter(Boolean)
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
  steps: builder.flow.value,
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

// Forms -----------------------------------------------------------------------

const closeForm = () => {
  formMode.value = null;
  builder.select(null);
  panelRef.value?.close();
};

// `id` is a step or START_NODE.
const openForm = id => {
  const isStart = id === START_NODE;
  builder.select(isStart ? null : id);
  formMode.value = isStart ? 'start' : 'step';
  if (view.value === 'list') panelRef.value?.open();
};

const openId = computed(() => {
  if (formMode.value === 'start') return START_NODE;
  return formMode.value === 'step' ? builder.selectedId.value : null;
});

const setView = value => {
  closeForm();
  view.value = value;
};

const onPanelClose = () => {
  if (view.value === 'list') closeForm();
};

// A step removed on the board closes its form.
watch(builder.selectedStep, step => {
  if (!step && formMode.value === 'step') closeForm();
});

const formTitle = computed(() =>
  formMode.value === 'step'
    ? builder.stepName(builder.selectedId.value)
    : t('CRM_FOLLOWUPS.TRIGGER.TITLE')
);

const deleteSelected = () => builder.remove(builder.selectedId.value);

const stepKinds = computed(() =>
  STEP_TYPES.map(type => ({
    type,
    label: t(`CRM_FOLLOWUPS.STEP_TYPES.${type}`),
    icon: STEP_ICONS[type],
  }))
);
const isFull = computed(() => builder.steps.value.length >= LIMITS.MAX_STEPS);

const addStep = type => openForm(builder.add(type));

// What the first box says.
const triggerText = useTriggerText(() => ({
  type: form.trigger_type,
  config: form.trigger_config,
  funnels: funnels.value,
  leadSources: leadSources.value,
}));
const startLines = computed(() => [
  triggerText.value || t('CRM_FOLLOWUPS.TRIGGER.CHOOSE'),
  form.stop_on_reply
    ? t('CRM_FOLLOWUPS.TRIGGER.STOPS_ON_REPLY')
    : t('CRM_FOLLOWUPS.TRIGGER.KEEPS_ON_REPLY'),
]);

// Boxes with something to fix, to go straight to them.
const problemLinks = computed(() => [
  ...(startProblems.value.length
    ? [{ id: START_NODE, label: t('CRM_FOLLOWUPS.TRIGGER.TITLE') }]
    : []),
  ...builder.steps.value
    .filter(step => builder.errors.value[step.id])
    .map(step => ({ id: step.id, label: builder.stepName(step.id) })),
]);

const tabs = computed(() => [
  { label: t('CRM_FOLLOWUPS.BUILDER.TAB_FLOW') },
  { label: t('CRM_FOLLOWUPS.BUILDER.TAB_RUNS') },
]);
const isOnFlow = computed(() => !(activeTab.value === 1 && flow.value));
const onTab = tab => {
  closeForm();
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
    closeForm();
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
      <TabBar
        v-if="flow && !isLoading"
        :tabs="tabs"
        :initial-active-tab="activeTab"
        @tab-changed="onTab"
      />
      <div
        v-if="!isLoading && !hasError && !isMissing"
        class="flex flex-wrap items-center gap-2 ms-auto"
      >
        <span v-if="hasChanges" class="text-xs text-n-amber-11">
          {{ t('CRM_FOLLOWUPS.BUILDER.UNSAVED') }}
        </span>
        <FlowViewSwitch
          v-if="isOnFlow"
          :view="view"
          text-scope="CRM_FOLLOWUPS.CANVAS"
          @change="setView"
        />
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
    <template v-else>
      <div
        v-if="saveError || flowProblems.length"
        role="alert"
        class="flex flex-col gap-1 px-4 py-2 text-sm border-b sm:px-6 border-n-weak text-n-ruby-11"
      >
        <p v-if="saveError" class="mb-0" data-test="save-error">
          {{ saveError }}
        </p>
        <ul
          v-if="flowProblems.length"
          class="flex flex-col gap-1 m-0 list-none"
          data-test="flow-problems"
        >
          <li v-for="problem in flowProblems" :key="problem">
            {{ problem }}
          </li>
        </ul>
        <div
          v-if="problemLinks.length && isOnFlow"
          class="flex flex-wrap gap-2"
          data-test="step-problems"
        >
          <Button
            v-for="link in problemLinks"
            :key="link.id"
            :label="link.label"
            icon="i-lucide-arrow-right"
            size="xs"
            color="ruby"
            variant="faded"
            type="button"
            @click="openForm(link.id)"
          />
        </div>
      </div>

      <div v-if="!isOnFlow" class="flex-1 min-h-0 overflow-auto">
        <div class="w-full max-w-3xl px-6 py-5 mx-auto">
          <FlowRuns :flow-id="flow.id" />
        </div>
      </div>

      <div
        v-else-if="view === 'canvas'"
        class="relative flex flex-1 min-h-0"
        data-test="canvas-view"
      >
        <FlowDock
          v-if="formMode"
          :title="formTitle"
          :done-label="t('CRM_FOLLOWUPS.BUILDER.DONE')"
          :delete-label="
            formMode === 'step' ? t('CRM_FOLLOWUPS.BUILDER.DELETE_STEP') : ''
          "
          @close="closeForm"
          @remove="deleteSelected"
        >
          <StepEditor
            v-if="formMode === 'step'"
            :key="builder.selectedId.value"
          />
          <template v-else>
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
            <TriggerEditor
              v-model:trigger-type="form.trigger_type"
              v-model:trigger-config="form.trigger_config"
              v-model:stop-on-reply="form.stop_on_reply"
              :funnels="funnels"
              :inboxes="inboxes"
              :lead-sources="leadSources"
              :error="triggerError"
            />
          </template>
        </FlowDock>
        <div class="relative flex-1 min-w-0 bg-n-background">
          <FollowupCanvas
            :key="flow?.id || 'new'"
            :open-id="openId"
            :start-lines="startLines"
            :start-problems="startProblems"
            @edit="openForm"
          />
          <p
            v-if="!builder.steps.value.length"
            class="absolute inset-x-0 px-6 mx-auto mb-0 text-sm text-center pointer-events-none top-20 sm:top-auto sm:bottom-10 max-w-xs text-n-slate-11"
          >
            {{ t('CRM_FOLLOWUPS.BUILDER.EMPTY_FLOW') }}
          </p>
        </div>
      </div>

      <div v-else class="flex-1 min-h-0 overflow-auto">
        <div
          class="flex flex-col w-full max-w-3xl gap-4 px-4 pt-4 pb-16 mx-auto sm:px-6"
        >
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
          <TriggerCard
            :trigger-type="form.trigger_type"
            :trigger-config="form.trigger_config"
            :stop-on-reply="form.stop_on_reply"
            :funnels="funnels"
            :lead-sources="leadSources"
            :error="triggerError"
            :is-selected="formMode === 'start'"
            @edit="openForm(START_NODE)"
          />
          <ol class="flex flex-col gap-3 m-0 list-none" data-test="steps">
            <li v-for="step in builder.steps.value" :key="step.id">
              <StepCard
                :step="step"
                :is-selected="openId === step.id"
                @edit="openForm(step.id)"
              />
            </li>
          </ol>
          <p
            v-if="!builder.steps.value.length"
            class="mb-0 text-sm text-center text-n-slate-11"
          >
            {{ t('CRM_FOLLOWUPS.BUILDER.EMPTY_FLOW') }}
          </p>
          <p v-if="isFull" class="mb-0 text-sm text-n-slate-11">
            {{
              t('CRM_FOLLOWUPS.BUILDER.TOO_MANY_STEPS', {
                max: LIMITS.MAX_STEPS,
              })
            }}
          </p>
          <FlowAddMenu
            v-else-if="!builder.isReadOnly.value"
            :label="t('CRM_FOLLOWUPS.BUILDER.ADD_STEP')"
            :kinds="stepKinds"
            @add="addStep"
          />
        </div>
      </div>
    </template>

    <SidePanel
      ref="panelRef"
      :title="formTitle"
      width="lg"
      @close="onPanelClose"
    >
      <template v-if="view === 'list'">
        <TriggerEditor
          v-if="formMode === 'start'"
          v-model:trigger-type="form.trigger_type"
          v-model:trigger-config="form.trigger_config"
          v-model:stop-on-reply="form.stop_on_reply"
          :funnels="funnels"
          :inboxes="inboxes"
          :lead-sources="leadSources"
          :error="triggerError"
        />
        <StepEditor
          v-else-if="formMode === 'step'"
          :key="builder.selectedId.value"
        />
      </template>
      <template #footer>
        <div class="flex items-center justify-between gap-2">
          <Button
            v-if="formMode === 'step'"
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
            @click="closeForm"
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
