<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useDebounceFn } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { CRM_EDIT_PERMISSIONS } from 'dashboard/constants/permissions';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import { apiErrorMessage } from '../composables/useFunnelBoard';
import { ROUTES } from '../helpers/constants';

// "Funnels" section of the conversation sidebar: the tasks of this
// conversation, a quick stage change and adding it to another funnel.
const props = defineProps({
  // Display id of the conversation, as in the address of the page.
  conversationId: { type: [Number, String], required: true },
});

const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const { can } = usePolicy();

const REALTIME_RELOAD_DELAY_MS = 500;

const tasks = ref([]);
const funnels = ref([]);
const isLoading = ref(false);
const hasLoaded = ref(false);
const hasError = ref(false);
const movingTaskId = ref(null);
const isAdding = ref(false);
const isSubmitting = ref(false);
const newFunnelId = ref('');
const newStageId = ref('');
let loadCount = 0;

const conversationNumber = computed(() => Number(props.conversationId));

const funnelById = computed(() =>
  Object.fromEntries(funnels.value.map(funnel => [funnel.id, funnel]))
);

// One task per conversation in each funnel.
const availableFunnels = computed(() => {
  const used = new Set(tasks.value.map(task => task.funnel_id));
  return funnels.value.filter(funnel => !used.has(funnel.id));
});

const stageOptions = funnelId =>
  (funnelById.value[funnelId]?.stages || []).map(stage => ({
    value: stage.id,
    label: stage.name,
  }));

const funnelOptions = computed(() =>
  availableFunnels.value.map(funnel => ({
    value: funnel.id,
    label: funnel.name,
  }))
);

const funnelName = task =>
  task.funnel?.name || funnelById.value[task.funnel_id]?.name || '';

const taskRoute = task =>
  accountScopedRoute(ROUTES.TASK, {
    funnelId: task.funnel_id,
    taskId: task.id,
  });

const resetAdd = () => {
  isAdding.value = false;
  newFunnelId.value = '';
  newStageId.value = '';
};

const load = async () => {
  loadCount += 1;
  const current = loadCount;
  isLoading.value = true;
  try {
    const { data } = await CrmFunnelsAPI.getConversationTasks(
      props.conversationId
    );
    if (current !== loadCount) return;
    tasks.value = data.payload || [];
    funnels.value = data.funnels || [];
    hasError.value = false;
    hasLoaded.value = true;
  } catch (error) {
    if (current !== loadCount) return;
    hasError.value = true;
  } finally {
    if (current === loadCount) isLoading.value = false;
  }
};

const reloadLater = useDebounceFn(load, REALTIME_RELOAD_DELAY_MS);

const changeStage = async (task, value) => {
  const stageId = Number(value);
  if (!stageId || stageId === task.stage_id) return;
  const previousStageId = task.stage_id;
  task.stage_id = stageId;
  movingTaskId.value = task.id;
  try {
    const { data } = await CrmFunnelsAPI.moveTask(task.funnel_id, task.id, {
      stageId,
      position: 0,
    });
    Object.assign(task, data);
    useAlert(t('CRM_FUNNELS.CONVERSATION.STAGE_CHANGED'));
  } catch (error) {
    task.stage_id = previousStageId;
    useAlert(apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR')));
  } finally {
    movingTaskId.value = null;
  }
};

const onFunnelChosen = () => {
  newStageId.value = '';
};

const addToFunnel = async () => {
  if (!newFunnelId.value || !newStageId.value) return;
  isSubmitting.value = true;
  try {
    await CrmFunnelsAPI.addConversationToFunnel(props.conversationId, {
      funnelId: Number(newFunnelId.value),
      stageId: Number(newStageId.value),
    });
    resetAdd();
    useAlert(t('CRM_FUNNELS.CONVERSATION.ADDED'));
    await load();
  } catch (error) {
    useAlert(apiErrorMessage(error, t('CRM_FUNNELS.GENERIC_ERROR')));
  } finally {
    isSubmitting.value = false;
  }
};

// Cards of this conversation changed somewhere else (board, automation).
const concernsThisConversation = payload => {
  const task = payload?.task;
  if (!task) return false;
  if (Number(task.conversation?.display_id) === conversationNumber.value) {
    return true;
  }
  return tasks.value.some(item => item.id === task.id);
};

const onTaskEvent = payload => {
  if (movingTaskId.value || isSubmitting.value) return;
  if (concernsThisConversation(payload)) reloadLater();
};

useEmitter(BUS_EVENTS.CRM_TASK_CREATED, onTaskEvent);
useEmitter(BUS_EVENTS.CRM_TASK_UPDATED, onTaskEvent);
useEmitter(BUS_EVENTS.CRM_TASK_DELETED, onTaskEvent);

watch(
  () => props.conversationId,
  () => {
    tasks.value = [];
    funnels.value = [];
    hasLoaded.value = false;
    hasError.value = false;
    resetAdd();
    load();
  },
  { immediate: true }
);
</script>

<template>
  <section
    class="flex flex-col gap-2"
    aria-labelledby="crm-conversation-funnels-title"
  >
    <header class="flex items-center gap-2">
      <Icon icon="i-lucide-square-kanban" class="size-4 text-n-slate-11" />
      <h3
        id="crm-conversation-funnels-title"
        class="text-sm font-medium text-n-slate-12 mb-0"
      >
        {{ t('CRM_FUNNELS.CONVERSATION.TITLE') }}
      </h3>
      <span
        v-if="hasLoaded"
        class="inline-flex items-center justify-center h-5 px-1.5 rounded-full min-w-5 bg-n-alpha-2 text-xs tabular-nums text-n-slate-11"
        data-test="funnels-count"
      >
        {{ tasks.length }}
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
      <p role="alert" class="text-sm text-n-ruby-11 mb-0">
        {{ t('CRM_FUNNELS.CONVERSATION.LOAD_ERROR') }}
      </p>
      <div>
        <Button
          :label="t('CRM_FUNNELS.RETRY')"
          size="xs"
          color="slate"
          variant="faded"
          type="button"
          @click="load"
        />
      </div>
    </div>
    <template v-else-if="hasLoaded">
      <p v-if="!funnels.length" class="text-xs text-n-slate-11 mb-0">
        {{ t('CRM_FUNNELS.CONVERSATION.NO_FUNNELS') }}
      </p>
      <template v-else>
        <p v-if="!tasks.length" class="text-xs text-n-slate-11 mb-0">
          {{ t('CRM_FUNNELS.CONVERSATION.EMPTY') }}
        </p>
        <ul v-else class="flex flex-col gap-3 m-0 list-none">
          <li
            v-for="task in tasks"
            :key="task.id"
            class="flex flex-col gap-1"
            :data-task-id="task.id"
          >
            <div class="flex items-center min-w-0 gap-2">
              <span class="text-sm truncate text-n-slate-12">
                {{ funnelName(task) }}
              </span>
              <RouterLink
                :to="taskRoute(task)"
                class="flex items-center justify-center flex-shrink-0 rounded size-6 ms-auto text-n-slate-11 hover:bg-n-alpha-2 hover:text-n-slate-12"
                :aria-label="
                  t('CRM_FUNNELS.CONVERSATION.OPEN_TASK', {
                    funnel: funnelName(task),
                  })
                "
                :title="
                  t('CRM_FUNNELS.CONVERSATION.OPEN_TASK', {
                    funnel: funnelName(task),
                  })
                "
              >
                <Icon
                  icon="i-lucide-square-arrow-out-up-right"
                  class="size-4"
                />
              </RouterLink>
            </div>
            <Select
              :model-value="task.stage_id"
              class="!w-full [&>select]:w-full"
              :options="stageOptions(task.funnel_id)"
              :aria-label="
                t('CRM_FUNNELS.CONVERSATION.STAGE_LABEL', {
                  funnel: funnelName(task),
                })
              "
              :disabled="movingTaskId === task.id || !can(CRM_EDIT_PERMISSIONS)"
              @update:model-value="value => changeStage(task, value)"
            />
          </li>
        </ul>

        <template v-if="availableFunnels.length && can(CRM_EDIT_PERMISSIONS)">
          <div v-if="!isAdding">
            <Button
              :label="t('CRM_FUNNELS.CONVERSATION.ADD')"
              icon="i-lucide-plus"
              size="xs"
              color="slate"
              variant="faded"
              type="button"
              @click="isAdding = true"
            />
          </div>
          <form
            v-else
            class="flex flex-col gap-2"
            @submit.prevent="addToFunnel"
          >
            <label class="flex flex-col gap-1">
              <span class="text-xs font-medium text-n-slate-11">
                {{ t('CRM_FUNNELS.CONVERSATION.FUNNEL_LABEL') }}
              </span>
              <Select
                v-model="newFunnelId"
                class="!w-full [&>select]:w-full"
                :options="funnelOptions"
                :placeholder="t('CRM_FUNNELS.SELECT_PLACEHOLDER')"
                :disabled="isSubmitting"
                @update:model-value="onFunnelChosen"
              />
            </label>
            <label class="flex flex-col gap-1">
              <span class="text-xs font-medium text-n-slate-11">
                {{ t('CRM_FUNNELS.CONVERSATION.NEW_STAGE_LABEL') }}
              </span>
              <Select
                v-model="newStageId"
                class="!w-full [&>select]:w-full"
                :options="stageOptions(Number(newFunnelId))"
                :placeholder="t('CRM_FUNNELS.SELECT_PLACEHOLDER')"
                :disabled="isSubmitting || !newFunnelId"
              />
            </label>
            <div class="flex items-center gap-2">
              <Button
                :label="t('CRM_FUNNELS.CONVERSATION.SUBMIT')"
                size="xs"
                type="submit"
                :is-loading="isSubmitting"
                :disabled="isSubmitting || !newFunnelId || !newStageId"
              />
              <Button
                :label="t('CRM_FUNNELS.CANCEL')"
                size="xs"
                color="slate"
                variant="ghost"
                type="button"
                :disabled="isSubmitting"
                @click="resetAdd"
              />
            </div>
          </form>
        </template>
        <p
          v-else-if="tasks.length && !availableFunnels.length"
          class="text-xs text-n-slate-11 mb-0"
        >
          {{ t('CRM_FUNNELS.CONVERSATION.ALL_FUNNELS_USED') }}
        </p>
      </template>
    </template>
  </section>
</template>
