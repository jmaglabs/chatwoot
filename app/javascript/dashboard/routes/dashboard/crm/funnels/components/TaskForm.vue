<script setup>
import { computed, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import ConversationPicker from './ConversationPicker.vue';
import { useFunnelFormat } from '../composables/useFunnelFormat';
import { NO_VALUE, PRIORITIES } from '../helpers/constants';
import { agentName } from '../helpers/funnels';
import { fromDateTimeInput, toDateTimeInput } from '../helpers/time';
import {
  centsToInput,
  parseMoneyToCents,
} from '../../../settings/crmAi/helpers';

// Create or edit a task. Selects start empty on a new task: whoever fills the
// form chooses. The stage only comes filled when the user clicked the "+" of
// a column.
const props = defineProps({
  task: { type: Object, default: null },
  stages: { type: Array, required: true },
  agents: { type: Array, default: () => [] },
  initialStageId: { type: Number, default: null },
  isSaving: { type: Boolean, default: false },
  errorMessage: { type: String, default: '' },
});

const emit = defineEmits(['submit', 'cancel']);

const { t, locale } = useI18n();
const { priorityLabel } = useFunnelFormat();

const TITLE_MAX = 255;
const DESCRIPTION_MAX = 10000;

const initialConversation = () => {
  const conversation = props.task?.conversation;
  if (!conversation) return null;
  return {
    displayId: conversation.display_id,
    contactName: props.task.contact?.name || '',
    inboxId: conversation.inbox_id,
  };
};

const form = reactive({
  title: props.task?.title || '',
  description: props.task?.description || '',
  stageId: props.task?.stage_id ?? props.initialStageId ?? '',
  priority: props.task ? props.task.priority || NO_VALUE : '',
  dueAt: toDateTimeInput(props.task?.due_at),
  assigneeId: props.task ? (props.task.assignee?.id ?? NO_VALUE) : '',
  conversation: initialConversation(),
  // Optional sale value (R$): what CRM > Metas sums for the won cards.
  value: centsToInput(props.task?.value_cents, locale.value),
});

const submitted = ref(false);

const titleError = computed(() =>
  submitted.value && !form.title.trim()
    ? t('CRM_FUNNELS.TASK.FORM.TITLE_REQUIRED')
    : ''
);

const stageError = computed(() =>
  submitted.value && !form.stageId
    ? t('CRM_FUNNELS.TASK.FORM.STAGE_REQUIRED')
    : ''
);

const valueCents = computed(() => parseMoneyToCents(form.value));

const valueError = computed(() =>
  Number.isNaN(valueCents.value) ? t('CRM_FUNNELS.TASK.FORM.VALUE_INVALID') : ''
);

const stageOptions = computed(() =>
  props.stages.map(stage => ({ value: stage.id, label: stage.name }))
);

const priorityOptions = computed(() => [
  { value: NO_VALUE, label: t('CRM_FUNNELS.NO_PRIORITY') },
  ...PRIORITIES.map(priority => ({
    value: priority,
    label: priorityLabel(priority),
  })),
]);

// The current assignee stays visible even if they left the funnel.
const assigneeOptions = computed(() => {
  const options = props.agents.map(agent => ({
    value: agent.id,
    label: agentName(agent),
  }));
  const current = props.task?.assignee;
  if (current && !options.some(option => option.value === current.id)) {
    options.push({ value: current.id, label: agentName(current) });
  }
  return [{ value: NO_VALUE, label: t('CRM_FUNNELS.UNASSIGNED') }, ...options];
});

const chosen = value => value !== '' && value !== NO_VALUE && value !== null;

const onSubmit = () => {
  submitted.value = true;
  if (titleError.value || stageError.value || valueError.value) return;
  const payload = {
    title: form.title.trim(),
    description: form.description.trim(),
    stage_id: Number(form.stageId),
    priority: chosen(form.priority) ? form.priority : NO_VALUE,
    due_at: fromDateTimeInput(form.dueAt),
    assignee_id: chosen(form.assigneeId) ? Number(form.assigneeId) : null,
    value_cents: valueCents.value,
  };
  // The link is only sent when it changed: someone without access to the
  // inbox of the linked conversation can still edit the rest of the task.
  const displayId = form.conversation?.displayId ?? null;
  if (displayId !== (props.task?.conversation?.display_id ?? null)) {
    payload.conversation_display_id = displayId;
  }
  emit('submit', payload);
};
</script>

<template>
  <form class="flex flex-col gap-5" novalidate @submit.prevent="onSubmit">
    <Input
      id="crm-task-title"
      v-model="form.title"
      :label="t('CRM_FUNNELS.TASK.FORM.TITLE_LABEL')"
      :placeholder="t('CRM_FUNNELS.TASK.FORM.TITLE_PLACEHOLDER')"
      :message="titleError"
      :message-type="titleError ? 'error' : 'info'"
      :maxlength="TITLE_MAX"
      :disabled="isSaving"
      :autofocus="!task"
    />

    <TextArea
      id="crm-task-description"
      v-model="form.description"
      :label="t('CRM_FUNNELS.TASK.FORM.DESCRIPTION_LABEL')"
      :placeholder="t('CRM_FUNNELS.TASK.FORM.DESCRIPTION_PLACEHOLDER')"
      :max-length="DESCRIPTION_MAX"
      :disabled="isSaving"
      auto-height
      min-height="6rem"
      max-height="20rem"
    />

    <div class="grid gap-5 sm:grid-cols-2">
      <label class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_FUNNELS.TASK.FORM.STAGE_LABEL') }}
        </span>
        <Select
          v-model="form.stageId"
          class="!w-full [&>select]:w-full"
          :options="stageOptions"
          :placeholder="t('CRM_FUNNELS.SELECT_PLACEHOLDER')"
          :error="stageError"
          :disabled="isSaving"
        />
        <span v-if="stageError" class="text-sm text-n-ruby-9">
          {{ stageError }}
        </span>
      </label>

      <label class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_FUNNELS.TASK.FORM.PRIORITY_LABEL') }}
        </span>
        <Select
          v-model="form.priority"
          class="!w-full [&>select]:w-full"
          :options="priorityOptions"
          :placeholder="t('CRM_FUNNELS.SELECT_PLACEHOLDER')"
          :disabled="isSaving"
        />
      </label>

      <Input
        id="crm-task-due"
        v-model="form.dueAt"
        type="datetime-local"
        :label="t('CRM_FUNNELS.TASK.FORM.DUE_LABEL')"
        :disabled="isSaving"
      />

      <label class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_FUNNELS.TASK.FORM.ASSIGNEE_LABEL') }}
        </span>
        <Select
          v-model="form.assigneeId"
          class="!w-full [&>select]:w-full"
          :options="assigneeOptions"
          :placeholder="t('CRM_FUNNELS.SELECT_PLACEHOLDER')"
          :disabled="isSaving"
        />
      </label>

      <Input
        id="crm-task-value"
        v-model="form.value"
        inputmode="decimal"
        :label="t('CRM_FUNNELS.TASK.FORM.VALUE_LABEL')"
        :placeholder="t('CRM_FUNNELS.TASK.FORM.VALUE_PLACEHOLDER')"
        :message="valueError"
        :message-type="valueError ? 'error' : 'info'"
        :disabled="isSaving"
      />
    </div>

    <ConversationPicker
      id="crm-task-conversation"
      v-model="form.conversation"
      :label="t('CRM_FUNNELS.TASK.FORM.CONVERSATION_LABEL')"
      :disabled="isSaving"
    />

    <p v-if="errorMessage" role="alert" class="text-sm text-n-ruby-11 mb-0">
      {{ errorMessage }}
    </p>

    <div class="flex items-center gap-2">
      <Button
        type="submit"
        :label="
          task
            ? t('CRM_FUNNELS.TASK.FORM.SUBMIT_SAVE')
            : t('CRM_FUNNELS.TASK.FORM.SUBMIT_CREATE')
        "
        :is-loading="isSaving"
        :disabled="isSaving"
      />
      <Button
        type="button"
        color="slate"
        variant="faded"
        :label="t('CRM_FUNNELS.CANCEL')"
        :disabled="isSaving"
        @click="emit('cancel')"
      />
    </div>
  </form>
</template>
