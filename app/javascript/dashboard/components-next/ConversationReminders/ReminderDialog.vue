<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter, useStore } from 'dashboard/composables/store';
import ConversationRemindersAPI from 'dashboard/api/conversationReminders';
import {
  fromLocalInput,
  quickRemindAt,
  toLocalInput,
} from 'dashboard/routes/dashboard/crm/reminderHelpers';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';

const props = defineProps({
  conversationId: {
    type: [String, Number],
    required: true,
  },
  inboxId: {
    type: [String, Number],
    default: null,
  },
});

const emit = defineEmits(['saved']);

const { t } = useI18n();
const store = useStore();
const currentUser = useMapGetter('getCurrentUser');
const assignableAgentsGetter = useMapGetter(
  'inboxAssignableAgents/getAssignableAgents'
);

const dialogRef = ref(null);
const editing = ref(null);
const remindAtLocal = ref('');
const userId = ref('');
const note = ref('');
const cancelOnReply = ref(false);
const isSaving = ref(false);
const error = ref('');

const agentName = agent => agent?.available_name || agent?.name || '';
const assignableAgents = computed(() => {
  if (!props.inboxId) return [];
  return (assignableAgentsGetter.value?.(props.inboxId) || []).filter(
    agent => !['AgentBot', 'Captain::Assistant'].includes(agent.assignee_type)
  );
});
const assigneeOptions = computed(() =>
  assignableAgents.value.map(agent => ({
    value: agent.id,
    label:
      agent.id === currentUser.value?.id
        ? t('CRM_REMINDERS.DIALOG.ME', { name: agentName(agent) })
        : agentName(agent),
  }))
);

function open(reminder = null) {
  error.value = '';
  editing.value = reminder;
  if (reminder) {
    remindAtLocal.value = reminder.remind_at
      ? toLocalInput(new Date(reminder.remind_at))
      : '';
    userId.value = reminder.user?.id ?? '';
    note.value = reminder.note || '';
    cancelOnReply.value = !!reminder.cancel_on_reply;
  } else {
    remindAtLocal.value = '';
    userId.value = '';
    note.value = '';
    cancelOnReply.value = false;
  }
  dialogRef.value?.open();
  if (props.inboxId) {
    Promise.resolve(
      store.dispatch('inboxAssignableAgents/fetch', [props.inboxId])
    ).catch(() => {});
  }
}

function setQuick(kind) {
  remindAtLocal.value = toLocalInput(quickRemindAt(kind, new Date()));
}

async function save() {
  if (isSaving.value) return;
  error.value = '';
  const remindAt = fromLocalInput(remindAtLocal.value);
  if (!remindAt || !userId.value) {
    error.value = t('CRM_REMINDERS.DIALOG.REQUIRED');
    return;
  }
  const payload = {
    remind_at: remindAt,
    user_id: userId.value,
    note: note.value.trim(),
    cancel_on_reply: cancelOnReply.value,
  };
  isSaving.value = true;
  try {
    if (editing.value) {
      await ConversationRemindersAPI.update(
        props.conversationId,
        editing.value.id,
        payload
      );
    } else {
      await ConversationRemindersAPI.create(props.conversationId, payload);
    }
    dialogRef.value?.close();
    emit('saved');
  } catch (failure) {
    error.value =
      failure?.response?.data?.message ||
      failure?.response?.data?.error ||
      t('CRM_REMINDERS.DIALOG.SAVE_ERROR');
  } finally {
    isSaving.value = false;
  }
}

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="
      editing
        ? t('CRM_REMINDERS.DIALOG.EDIT_TITLE')
        : t('CRM_REMINDERS.DIALOG.NEW_TITLE')
    "
    :confirm-button-label="t('CRM_REMINDERS.DIALOG.SAVE')"
    :cancel-button-label="t('CRM_REMINDERS.DIALOG.CANCEL')"
    :is-loading="isSaving"
    width="md"
    overflow-y-auto
    @confirm="save"
  >
    <div class="flex flex-col gap-4">
      <div class="flex flex-col gap-2">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_REMINDERS.DIALOG.WHEN') }}
        </span>
        <div class="flex flex-wrap gap-2">
          <Button
            type="button"
            size="sm"
            variant="faded"
            color="slate"
            :label="t('CRM_REMINDERS.DIALOG.IN_ONE_HOUR')"
            @click="setQuick('hour')"
          />
          <Button
            type="button"
            size="sm"
            variant="faded"
            color="slate"
            :label="t('CRM_REMINDERS.DIALOG.TOMORROW_NINE')"
            @click="setQuick('tomorrow')"
          />
          <Button
            type="button"
            size="sm"
            variant="faded"
            color="slate"
            :label="t('CRM_REMINDERS.DIALOG.MONDAY_NINE')"
            @click="setQuick('monday')"
          />
        </div>
        <Input
          v-model="remindAtLocal"
          type="datetime-local"
          :label="t('CRM_REMINDERS.DIALOG.DATE_TIME')"
        />
      </div>

      <div class="flex flex-col gap-1">
        <span class="text-sm font-medium text-n-slate-12">
          {{ t('CRM_REMINDERS.DIALOG.FOR_WHO') }}
        </span>
        <Select
          v-model="userId"
          :options="assigneeOptions"
          :placeholder="t('CRM_REMINDERS.DIALOG.SELECT')"
          :aria-label="t('CRM_REMINDERS.DIALOG.FOR_WHO')"
        />
      </div>

      <TextArea
        v-model="note"
        :label="t('CRM_REMINDERS.DIALOG.NOTE')"
        :placeholder="t('CRM_REMINDERS.DIALOG.NOTE_PLACEHOLDER')"
        :max-length="500"
        show-character-count
        min-height="5rem"
      />

      <label class="flex items-center gap-2 text-sm text-n-slate-12">
        <input v-model="cancelOnReply" type="checkbox" />
        {{ t('CRM_REMINDERS.DIALOG.CANCEL_ON_REPLY') }}
      </label>

      <p v-if="error" role="alert" class="m-0 text-sm text-n-ruby-11">
        {{ error }}
      </p>
    </div>
  </Dialog>
</template>
