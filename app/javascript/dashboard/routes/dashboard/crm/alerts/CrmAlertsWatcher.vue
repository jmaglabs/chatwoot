<script setup>
// Renderless: keeps the number of "Precisa de você" on the menu up to date (on
// events, on coming back to the window and every minute) and shows a toast
// when the AI passes a conversation to people, opens a case or a case needs the
// team again (the answer did not reach the customer, or the customer answered).
// The server only sends the events to administrators and members of the inbox;
// the AI spending alerts go only to administrators. The toast opens the
// conversations waiting for guidance, so it is only for who has them, and never
// for an email conversation: those live in the Webmail.
import { onBeforeUnmount, onMounted, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { useStore } from 'dashboard/composables/store';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { ATTENDANCE_PERMISSIONS } from 'dashboard/constants/permissions';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { ATTENDANCE_ROUTE } from '../attendance/attendance.routes';

const props = defineProps({
  // Off: the count still updates, without toasts.
  toasts: { type: Boolean, default: true },
});

// What has no event of its own (actions to approve, comments, reviews).
const REFRESH_MS = 60000;

const { t } = useI18n();
const store = useStore();
const { accountId, accountScopedRoute } = useAccount();
const { can } = usePolicy();

const refresh = () => store.dispatch('crmAlerts/fetchSummary');

const toast = (message, query) => {
  if (!props.toasts || !can(ATTENDANCE_PERMISSIONS)) return;

  useAlert(message, {
    type: 'link',
    to: accountScopedRoute(ATTENDANCE_ROUTE, undefined, query),
    message: t('CRM_ALERTS.TOAST_ACTION'),
    duration: 8000,
  });
};

const onHandoffUpdated = data => {
  refresh();
  if (data?.email) return;
  if (!data?.created || data.handoff?.status !== 'open') return;

  toast(
    t('CRM_ALERTS.TOAST', {
      name: data.handoff.contact_name || t('CRM_ALERTS.NO_CONTACT'),
    }),
    { tab: 'guidance' }
  );
};

const onCaseUpdated = data => {
  refresh();
  if (data?.email) return;
  const {
    status,
    attention,
    conversation_id: id,
    title,
  } = data?.support_case || {};
  if (status !== 'open' || !(data.created || attention)) return;

  const message = {
    not_sent: () => t('CRM_ALERTS.TOAST_CASE_NOT_SENT', { id, title }),
    customer_answered: () => t('CRM_ALERTS.TOAST_CASE_ANSWERED', { id, title }),
    customer_added: () => t('CRM_ALERTS.TOAST_CASE_ADDED', { id, title }),
  }[attention];
  toast(message ? message() : t('CRM_ALERTS.TOAST_CASE', { id, title }), {
    tab: 'guidance',
    type: 'case',
  });
};

const onBudgetAlertUpdated = data => {
  refresh();
  const { status, percent } = data?.budget_alert || {};
  if (!data?.created || status !== 'open') return;

  toast(
    percent >= 100
      ? t('CRM_ALERTS.BUDGET.LIMIT_REACHED')
      : t('CRM_ALERTS.BUDGET.NEAR_LIMIT', { percent })
  );
};

watch(accountId, id => id && refresh(), { immediate: true });

const refreshIfSeen = () => {
  if (!document.hidden) refresh();
};
let timer = null;
onMounted(() => {
  timer = setInterval(refreshIfSeen, REFRESH_MS);
  window.addEventListener('focus', refreshIfSeen);
});
onBeforeUnmount(() => {
  clearInterval(timer);
  window.removeEventListener('focus', refreshIfSeen);
});
useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, onHandoffUpdated);
useEmitter(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, onCaseUpdated);
useEmitter(BUS_EVENTS.CRM_AI_BUDGET_ALERT_UPDATED, onBudgetAlertUpdated);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, refresh);
</script>

<template>
  <span class="hidden" />
</template>
