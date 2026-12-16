<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { reminderStatusClass } from 'dashboard/routes/dashboard/crm/reminderHelpers';
import ReminderActions from './ReminderActions.vue';

const props = defineProps({
  reminder: {
    type: Object,
    required: true,
  },
});

const emit = defineEmits(['changed']);

const { t, locale } = useI18n();
const { accountScopedRoute } = useAccount();

const dateFormat = computed(
  () =>
    new Intl.DateTimeFormat(locale.value.replace('_', '-'), {
      dateStyle: 'short',
      timeStyle: 'short',
    })
);
const when = computed(() =>
  dateFormat.value.format(new Date(props.reminder.remind_at))
);
const statusLabel = computed(() => {
  switch (props.reminder.status) {
    case 'scheduled':
      return t('CRM_REMINDERS.STATUS.SCHEDULED');
    case 'notified':
      return t('CRM_REMINDERS.STATUS.OVERDUE');
    case 'done':
      return t('CRM_REMINDERS.STATUS.DONE');
    default:
      return t('CRM_REMINDERS.STATUS.CANCELLED');
  }
});
const reason = computed(() => {
  if (props.reminder.cancelled_reason === 'customer_replied')
    return t('CRM_REMINDERS.STATUS.REASON_CUSTOMER_REPLIED');
  if (props.reminder.cancelled_reason === 'no_access')
    return t('CRM_REMINDERS.STATUS.REASON_NO_ACCESS');
  return '';
});
const contactName = computed(
  () =>
    props.reminder.conversation?.contact_name ||
    t('CRM_REMINDERS.CONVERSATION', {
      id: props.reminder.conversation_id,
    })
);
</script>

<template>
  <li class="flex flex-col gap-2 py-3">
    <div class="flex flex-wrap items-start justify-between gap-2">
      <div class="flex min-w-0 flex-col gap-1">
        <RouterLink
          :to="
            accountScopedRoute('inbox_conversation', {
              conversation_id: reminder.conversation_id,
            })
          "
          class="font-medium text-n-slate-12 hover:underline"
        >
          {{ contactName }}
        </RouterLink>
        <p v-if="reminder.note" class="m-0 text-sm text-n-slate-12">
          {{ reminder.note }}
        </p>
        <div class="flex flex-wrap gap-x-3 gap-y-1 text-sm text-n-slate-11">
          <span>{{ when }}</span>
          <span v-if="reminder.user">
            {{ t('CRM_REMINDERS.FOR_WHO', { name: reminder.user.name }) }}
          </span>
          <span v-if="reminder.created_by">
            {{
              t('CRM_REMINDERS.CREATED_BY', {
                name: reminder.created_by.name,
              })
            }}
          </span>
        </div>
      </div>
      <div class="flex flex-col items-end gap-1">
        <span
          class="rounded-full px-2 py-0.5 text-xs font-medium"
          :class="reminderStatusClass(reminder.status)"
        >
          {{ statusLabel }}
        </span>
        <span v-if="reason" class="text-xs text-n-slate-11">{{ reason }}</span>
      </div>
    </div>
    <ReminderActions
      :reminder="reminder"
      :conversation-id="reminder.conversation_id"
      :inbox-id="reminder.conversation?.inbox_id"
      class="self-end"
      @changed="emit('changed')"
    />
  </li>
</template>
