<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import { CRM_EDIT_PERMISSIONS } from 'dashboard/constants/permissions';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import TaskDetails from '../components/TaskDetails.vue';
import TaskForm from '../components/TaskForm.vue';
import { apiErrorMessage } from '../composables/useFunnelBoard';
import { ROUTES } from '../helpers/constants';
import { assignableAgents, sortByName } from '../helpers/funnels';

// New task, or one task in view and edit mode. The same instance is reused
// when the route changes between tasks, so everything follows the route.
const { t } = useI18n();
const router = useRouter();
const store = useStore();
const { route, accountScopedRoute } = useAccount();
const allAgents = useMapGetter('agents/getAgents');
const { can } = usePolicy();

const funnel = ref(null);
const task = ref(null);
const isLoading = ref(false);
const hasError = ref(false);
const isGone = ref(false);
const isEditing = ref(false);
const isSaving = ref(false);
const isDeleting = ref(false);
const saveError = ref('');
const deleteDialog = ref(null);
let loadCount = 0;

const funnelId = computed(() => Number(route.params.funnelId));
const taskId = computed(() => Number(route.params.taskId) || null);
const isNew = computed(() => route.name === ROUTES.TASK_NEW);
const stages = computed(() => funnel.value?.stages || []);

const agents = computed(() =>
  sortByName(assignableAgents(allAgents.value, funnel.value))
);

// Only a stage of this funnel coming from the "+" of a column.
const initialStageId = computed(() => {
  const stageId = Number(route.query.stage_id);
  return stages.value.some(stage => stage.id === stageId) ? stageId : null;
});

const pageTitle = computed(() => {
  if (isNew.value) return t('CRM_FUNNELS.TASK.NEW_TITLE');
  if (isEditing.value) return t('CRM_FUNNELS.TASK.EDIT_TITLE');
  return task.value?.title || '';
});

const boardRoute = computed(() =>
  accountScopedRoute(ROUTES.BOARD, { funnelId: funnelId.value })
);

const goToBoard = () => router.push(boardRoute.value);

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  hasError.value = false;
  isGone.value = false;
  isEditing.value = false;
  saveError.value = '';
  try {
    const [funnelResponse, taskResponse] = await Promise.all([
      CrmFunnelsAPI.show(funnelId.value),
      isNew.value
        ? Promise.resolve(null)
        : CrmFunnelsAPI.getTask(funnelId.value, taskId.value),
    ]);
    if (current !== loadCount) return;
    funnel.value = funnelResponse.data;
    task.value = taskResponse?.data || null;
  } catch (error) {
    if (current !== loadCount) return;
    funnel.value = null;
    task.value = null;
    hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const refreshTask = async () => {
  try {
    const { data } = await CrmFunnelsAPI.getTask(funnelId.value, taskId.value);
    if (task.value?.id === data.id) task.value = data;
  } catch (error) {
    // The task on screen stays as it is.
  }
};

const onSubmit = async payload => {
  isSaving.value = true;
  saveError.value = '';
  try {
    if (isNew.value) {
      await CrmFunnelsAPI.createTask(funnelId.value, payload);
      useAlert(t('CRM_FUNNELS.TASK.CREATED'));
      goToBoard();
      return;
    }
    const { data } = await CrmFunnelsAPI.updateTask(
      funnelId.value,
      taskId.value,
      payload
    );
    task.value = data;
    isEditing.value = false;
    useAlert(t('CRM_FUNNELS.TASK.SAVED'));
  } catch (error) {
    saveError.value = apiErrorMessage(error, t('CRM_FUNNELS.TASK.SAVE_ERROR'));
  } finally {
    isSaving.value = false;
  }
};

const onCancel = () => {
  if (isNew.value) {
    goToBoard();
    return;
  }
  saveError.value = '';
  isEditing.value = false;
};

const confirmDelete = async () => {
  isDeleting.value = true;
  try {
    await CrmFunnelsAPI.deleteTask(funnelId.value, taskId.value);
    deleteDialog.value?.close();
    useAlert(t('CRM_FUNNELS.TASK.DELETED'));
    goToBoard();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FUNNELS.TASK.DELETE_ERROR')));
  } finally {
    isDeleting.value = false;
  }
};

const isThisTask = payload =>
  !isNew.value &&
  Number(payload?.funnel_id) === funnelId.value &&
  Number(payload?.task?.id) === taskId.value;

// Changes made by other people show up while the task is open.
useEmitter(BUS_EVENTS.CRM_TASK_UPDATED, payload => {
  if (isThisTask(payload) && !isEditing.value && !isSaving.value) {
    refreshTask();
  }
});

useEmitter(BUS_EVENTS.CRM_TASK_DELETED, payload => {
  if (isThisTask(payload) && !isDeleting.value) {
    isGone.value = true;
    isEditing.value = false;
  }
});

watch(
  () => [funnelId.value, taskId.value, route.name],
  () => {
    if (funnelId.value) load();
  },
  { immediate: true }
);

onMounted(() => {
  store.dispatch('agents/get');
});
</script>

<template>
  <main
    class="flex flex-col flex-1 h-full min-w-0 overflow-y-auto bg-n-surface-1"
  >
    <div
      class="flex flex-col w-full max-w-5xl gap-6 px-4 pt-4 pb-8 mx-auto sm:px-6"
    >
      <div class="flex flex-wrap items-center gap-2">
        <Button
          :label="funnel?.name || t('CRM_FUNNELS.BACK')"
          icon="i-lucide-arrow-left"
          size="sm"
          color="slate"
          variant="ghost"
          type="button"
          :title="t('CRM_FUNNELS.TASK.BACK_TO_BOARD')"
          @click="goToBoard"
        />
        <div
          v-if="task && !isNew && !isEditing && !isGone"
          class="flex items-center gap-2 ms-auto"
        >
          <Button
            v-if="can(CRM_EDIT_PERMISSIONS)"
            :label="t('CRM_FUNNELS.TASK.EDIT')"
            icon="i-lucide-pencil"
            size="sm"
            color="slate"
            variant="faded"
            type="button"
            @click="isEditing = true"
          />
          <Button
            v-if="can('crm_delete')"
            :label="t('CRM_FUNNELS.TASK.DELETE')"
            icon="i-lucide-trash-2"
            size="sm"
            color="slate"
            variant="ghost"
            type="button"
            @click="deleteDialog?.open()"
          />
        </div>
      </div>

      <div v-if="isLoading" class="flex justify-center py-10">
        <Spinner />
      </div>
      <div
        v-else-if="hasError"
        class="flex flex-col items-center gap-3 py-10 text-center"
      >
        <p role="alert" class="text-sm text-n-ruby-11 mb-0">
          {{ t('CRM_FUNNELS.TASK.LOAD_ERROR') }}
        </p>
        <Button
          :label="t('CRM_FUNNELS.RETRY')"
          size="sm"
          color="slate"
          variant="faded"
          type="button"
          @click="load"
        />
      </div>
      <p
        v-else-if="isGone"
        class="py-10 text-sm text-center text-n-slate-11 mb-0"
      >
        {{ t('CRM_FUNNELS.TASK.GONE') }}
      </p>
      <template v-else-if="funnel">
        <h1
          class="text-heading-1 break-words text-n-slate-12 mb-0"
          :class="{ 'line-clamp-3': !isNew && !isEditing }"
        >
          {{ pageTitle }}
        </h1>
        <TaskForm
          v-if="isNew || isEditing"
          :key="isNew ? `new-${initialStageId}` : `edit-${task?.id}`"
          :task="isNew ? null : task"
          :stages="stages"
          :agents="agents"
          :initial-stage-id="isNew ? initialStageId : null"
          :is-saving="isSaving"
          :error-message="saveError"
          @submit="onSubmit"
          @cancel="onCancel"
        />
        <TaskDetails v-else-if="task" :task="task" :stages="stages" />
      </template>
    </div>

    <Dialog
      ref="deleteDialog"
      type="edit"
      :title="t('CRM_FUNNELS.TASK.DELETE_TITLE')"
      :description="t('CRM_FUNNELS.TASK.DELETE_DESCRIPTION')"
      :confirm-button-label="t('CRM_FUNNELS.TASK.DELETE')"
      :cancel-button-label="t('CRM_FUNNELS.CANCEL')"
      :is-loading="isDeleting"
      @confirm="confirmDelete"
    />
  </main>
</template>
