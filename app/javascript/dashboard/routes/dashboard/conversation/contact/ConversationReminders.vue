<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import ConversationRemindersAPI from 'dashboard/api/conversationReminders';
import { reminderStatusClass } from 'dashboard/routes/dashboard/crm/reminderHelpers';
import ReminderDialog from 'dashboard/components-next/ConversationReminders/ReminderDialog.vue';
import ReminderActions from 'dashboard/components-next/ConversationReminders/ReminderActions.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';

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

const { t, locale } = useI18n();
const dialogRef = ref(null);
const reminders = ref([]);
const isLoading = ref(false);
const hasError = ref(false);

const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);

function formatWhen(value) {
  return dateFormat.value.format(new Date(value));
}

function statusLabel(reminder) {
  switch (reminder.status) {
    case 'scheduled':
      return t('CRM_REMINDERS.STATUS.SCHEDULED');
    case 'notified':
      return t('CRM_REMINDERS.STATUS.OVERDUE');
    case 'done':
      return t('CRM_REMINDERS.STATUS.DONE');
    default:
      return t('CRM_REMINDERS.STATUS.CANCELLED');
  }
}

function reasonLabel(reminder) {
  if (reminder.cancelled_reason === 'customer_replied')
    return t('CRM_REMINDERS.STATUS.REASON_CUSTOMER_REPLIED');
  if (reminder.cancelled_reason === 'no_access')
    return t('CRM_REMINDERS.STATUS.REASON_NO_ACCESS');
  return '';
}

async function load() {
  if (!props.conversationId) return;
  isLoading.value = true;
  hasError.value = false;
  try {
    const { data } = await ConversationRemindersAPI.listForConversation(
      props.conversationId
    );
    reminders.value = data.payload || [];
  } catch {
    hasError.value = true;
  } finally {
    isLoading.value = false;
  }
}

function openNew() {
  dialogRef.value?.open();
}

watch(() => props.conversationId, load, { immediate: true });
</script>

<template>
  <div class="flex flex-col gap-2 px-4 pb-3">
    <div class="flex items-center justify-between gap-2 pt-2">
      <Button
        size="xs"
        variant="ghost"
        color="slate"
        icon="i-lucide-plus"
        :label="t('CRM_REMINDERS.NEW')"
        :disabled="isLoading"
        @click="openNew"
      />
    </div>

    <Spinner v-if="isLoading" class="self-center" />
    <template v-else-if="hasError">
      <p role="alert" class="m-0 text-sm text-n-ruby-11">
        {{ t('CRM_REMINDERS.LOAD_ERROR') }}
      </p>
      <Button
        size="xs"
        variant="ghost"
        color="slate"
        class="self-start"
        :label="t('CRM_REMINDERS.RETRY')"
        @click="load"
      />
    </template>
    <ul
      v-else-if="reminders.length"
      class="m-0 flex list-none flex-col gap-2 p-0"
    >
      <li
        v-for="reminder in reminders"
        :key="reminder.id"
        class="flex flex-col gap-1 rounded-lg border border-n-weak p-2"
      >
        <div class="flex items-start justify-between gap-2">
          <span class="text-xs text-n-slate-11">
            {{ formatWhen(reminder.remind_at) }}
          </span>
          <span
            class="rounded-full px-2 py-0.5 text-xs font-medium"
            :class="reminderStatusClass(reminder.status)"
          >
            {{ statusLabel(reminder) }}
          </span>
        </div>
        <span v-if="reminder.user" class="text-xs text-n-slate-11">
          {{ t('CRM_REMINDERS.FOR_WHO', { name: reminder.user.name }) }}
        </span>
        <p v-if="reminder.note" class="m-0 text-sm text-n-slate-12">
          {{ reminder.note }}
        </p>
        <span v-if="reasonLabel(reminder)" class="text-xs text-n-slate-11">
          {{ reasonLabel(reminder) }}
        </span>
        <ReminderActions
          v-if="reminder.can_manage"
          :reminder="reminder"
          :conversation-id="conversationId"
          :inbox-id="inboxId"
          class="self-end"
          @changed="load"
        />
      </li>
    </ul>
    <p v-else class="m-0 py-2 text-sm text-n-slate-11">
      {{ t('CRM_REMINDERS.EMPTY_PANEL') }}
    </p>

    <ReminderDialog
      ref="dialogRef"
      :conversation-id="conversationId"
      :inbox-id="inboxId"
      @saved="load"
    />
  </div>
</template>
