<script setup>
// Renderless: keeps the Central de alertas count of the sidebar up to date
// and shows a toast when the AI passes a conversation to people or opens a
// case. The server only sends the events to administrators and members of the
// inbox.
import { watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useEmitter } from 'dashboard/composables/emitter';
import { useStore } from 'dashboard/composables/store';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { ALERTS_ROUTE } from './alerts.routes';

const { t } = useI18n();
const store = useStore();
const { accountId, accountScopedRoute } = useAccount();

const refresh = () => store.dispatch('crmAlerts/fetchSummary');

const toast = (message, query) =>
  useAlert(message, {
    type: 'link',
    to: accountScopedRoute(ALERTS_ROUTE, undefined, query),
    message: t('CRM_ALERTS.TOAST_ACTION'),
    duration: 8000,
  });

const onHandoffUpdated = data => {
  refresh();
  if (!data?.created || data.handoff?.status !== 'open') return;

  toast(
    t('CRM_ALERTS.TOAST', {
      name: data.handoff.contact_name || t('CRM_ALERTS.NO_CONTACT'),
    })
  );
};

const onCaseUpdated = data => {
  refresh();
  if (!data?.created || data.support_case?.status !== 'open') return;

  toast(
    t('CRM_ALERTS.TOAST_CASE', {
      id: data.support_case.conversation_id,
      title: data.support_case.title,
    }),
    { type: 'case' }
  );
};

watch(accountId, id => id && refresh(), { immediate: true });
useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, onHandoffUpdated);
useEmitter(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, onCaseUpdated);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, refresh);
</script>

<template>
  <span class="hidden" />
</template>
