<script setup>
// Renderless: keeps the Central de alertas count of the sidebar up to date
// and shows a toast when the AI passes a conversation to people. The server
// only sends the event to administrators and members of the inbox.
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

const onHandoffUpdated = data => {
  refresh();
  if (!data?.created || data.handoff?.status !== 'open') return;

  useAlert(
    t('CRM_ALERTS.TOAST', {
      name: data.handoff.contact_name || t('CRM_ALERTS.NO_CONTACT'),
    }),
    {
      type: 'link',
      to: accountScopedRoute(ALERTS_ROUTE),
      message: t('CRM_ALERTS.TOAST_ACTION'),
      duration: 8000,
    }
  );
};

watch(accountId, id => id && refresh(), { immediate: true });
useEmitter(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, onHandoffUpdated);
useEmitter(BUS_EVENTS.WEBSOCKET_RECONNECT, refresh);
</script>

<template>
  <span class="hidden" />
</template>
