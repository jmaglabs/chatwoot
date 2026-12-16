<script setup>
import { computed, ref } from 'vue';
import { vOnClickOutside } from '@vueuse/components';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import ConversationRemindersAPI from 'dashboard/api/conversationReminders';
import { quickRemindAt } from 'dashboard/routes/dashboard/crm/reminderHelpers';
import Button from 'dashboard/components-next/button/Button.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ReminderDialog from './ReminderDialog.vue';

const props = defineProps({
  reminder: {
    type: Object,
    required: true,
  },
  conversationId: {
    type: [String, Number],
    required: true,
  },
  inboxId: {
    type: [String, Number],
    default: null,
  },
});

const emit = defineEmits(['changed']);

const { t } = useI18n();
const editDialogRef = ref(null);
const deleteDialogRef = ref(null);
const snoozeMenuOpen = ref(false);
const isDeleting = ref(false);

const isPending = computed(() =>
  ['scheduled', 'notified'].includes(props.reminder.status)
);

const snoozeItems = computed(() => [
  {
    action: 'hour',
    label: t('CRM_REMINDERS.ACTIONS.SNOOZE_ONE_HOUR'),
  },
  {
    action: 'tomorrow',
    label: t('CRM_REMINDERS.ACTIONS.SNOOZE_TOMORROW'),
  },
  {
    action: 'custom',
    label: t('CRM_REMINDERS.ACTIONS.SNOOZE_CUSTOM'),
  },
]);

function closeSnooze() {
  snoozeMenuOpen.value = false;
}

function openEdit() {
  closeSnooze();
  editDialogRef.value?.open(props.reminder);
}

async function complete() {
  try {
    await ConversationRemindersAPI.complete(
      props.conversationId,
      props.reminder.id
    );
    emit('changed');
  } catch {
    useAlert(t('CRM_REMINDERS.ACTION_ERROR'));
  }
}

async function snooze(kind) {
  closeSnooze();
  if (kind === 'custom') {
    openEdit();
    return;
  }
  try {
    await ConversationRemindersAPI.update(
      props.conversationId,
      props.reminder.id,
      { remind_at: quickRemindAt(kind, new Date()).toISOString() }
    );
    emit('changed');
  } catch {
    useAlert(t('CRM_REMINDERS.ACTION_ERROR'));
  }
}

function onSnoozeAction({ action }) {
  snooze(action);
}

function openDeleteConfirm() {
  deleteDialogRef.value?.open();
}

async function confirmDelete() {
  if (isDeleting.value) return;
  isDeleting.value = true;
  try {
    await ConversationRemindersAPI.destroy(
      props.conversationId,
      props.reminder.id
    );
    deleteDialogRef.value?.close();
    emit('changed');
  } catch {
    useAlert(t('CRM_REMINDERS.DELETE_ERROR'));
  } finally {
    isDeleting.value = false;
  }
}
</script>

<template>
  <div class="flex flex-wrap items-center gap-1">
    <template v-if="isPending && reminder.can_manage">
      <Button
        size="xs"
        variant="ghost"
        color="slate"
        :label="t('CRM_REMINDERS.ACTIONS.COMPLETE')"
        @click="complete"
      />
      <div v-on-click-outside="closeSnooze" class="relative">
        <Button
          size="xs"
          variant="ghost"
          color="slate"
          :aria-expanded="snoozeMenuOpen"
          :label="t('CRM_REMINDERS.ACTIONS.SNOOZE')"
          @click="snoozeMenuOpen = !snoozeMenuOpen"
        />
        <DropdownMenu
          v-if="snoozeMenuOpen"
          class="absolute end-0 z-30 mt-1 w-48"
          :menu-items="snoozeItems"
          @action="onSnoozeAction"
        />
      </div>
      <Button
        size="xs"
        variant="ghost"
        color="slate"
        :label="t('CRM_REMINDERS.ACTIONS.EDIT')"
        @click="openEdit"
      />
    </template>
    <Button
      v-if="reminder.can_manage"
      size="xs"
      variant="ghost"
      color="slate"
      :label="t('CRM_REMINDERS.ACTIONS.DELETE')"
      @click="openDeleteConfirm"
    />
    <ReminderDialog
      ref="editDialogRef"
      :conversation-id="conversationId"
      :inbox-id="inboxId"
      @saved="emit('changed')"
    />
    <Dialog
      ref="deleteDialogRef"
      :title="t('CRM_REMINDERS.DELETE_CONFIRM.TITLE')"
      :confirm-button-label="t('CRM_REMINDERS.DELETE_CONFIRM.CONFIRM')"
      :cancel-button-label="t('CRM_REMINDERS.ACTIONS.CANCEL')"
      :is-loading="isDeleting"
      @confirm="confirmDelete"
    />
  </div>
</template>
