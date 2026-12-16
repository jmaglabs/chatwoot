<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useTimeoutPoll } from '@vueuse/core';
import WhatsappChannelAPI from 'dashboard/api/channel/whatsappChannel';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import { useAlert } from 'dashboard/composables';
import WahaConnection from './WahaConnection.vue';

const props = defineProps({
  inboxId: { type: [Number, String], required: true },
  phoneNumber: { type: String, default: '' },
});

// Slower than the QR screen: this only keeps the badge fresh. Reading the state does not
// email the admins again (the server warns once per disconnect).
const POLL_INTERVAL = 15000;

const { t } = useI18n();
const session = ref(null);
const hasError = ref(false);
const isModalOpen = ref(false);
const dialogRef = ref(null);

const status = computed(() => session.value?.status || '');
const isConnected = computed(() => session.value?.connected === true);

const state = computed(() => {
  if (isConnected.value) return 'CONNECTED';
  if (hasError.value || status.value === 'FAILED') return 'FAILED';
  if (['STOPPED', 'MISSING'].includes(status.value)) return 'DISCONNECTED';
  if (status.value) return 'WAITING_QR';
  return 'LOADING';
});

const stateLabel = computed(() => {
  const labels = {
    CONNECTED: t('INBOX_MGMT.WAHA.CONNECTION.CONNECTED'),
    DISCONNECTED: t('INBOX_MGMT.WAHA.CONNECTION.DISCONNECTED'),
    WAITING_QR: t('INBOX_MGMT.WAHA.CONNECTION.WAITING_QR'),
    FAILED: t('INBOX_MGMT.WAHA.CONNECTION.FAILED'),
    LOADING: t('INBOX_MGMT.WAHA.STATUS.LOADING'),
  };
  return labels[state.value];
});

const stateClass = computed(() => {
  const classes = {
    CONNECTED: 'bg-n-teal-3 text-n-teal-11',
    DISCONNECTED: 'bg-n-ruby-3 text-n-ruby-11',
    FAILED: 'bg-n-ruby-3 text-n-ruby-11',
    WAITING_QR: 'bg-n-amber-3 text-n-amber-11',
    LOADING: 'bg-n-slate-3 text-n-slate-11',
  };
  return classes[state.value];
});

const connectedAs = computed(() =>
  [session.value?.me_name, session.value?.me_phone].filter(Boolean).join(' · ')
);

const fetchSession = async () => {
  try {
    const { data } = await WhatsappChannelAPI.getWahaSession(props.inboxId);
    session.value = data;
    hasError.value = false;
  } catch {
    hasError.value = true;
  }
};

const { pause, resume } = useTimeoutPoll(fetchSession, POLL_INTERVAL, {
  immediate: false,
});

const openModal = () => {
  // The modal polls on its own; avoid two loops against the same session.
  pause();
  isModalOpen.value = true;
  dialogRef.value?.open();
};

const onModalClose = () => {
  isModalOpen.value = false;
  resume();
};

const onConnected = data => {
  session.value = data;
  hasError.value = false;
  dialogRef.value?.close();
  useAlert(t('INBOX_MGMT.WAHA.CONNECTION.CONNECTED_ALERT'));
};

onMounted(async () => {
  await fetchSession();
  resume();
});
</script>

<template>
  <div class="flex flex-col gap-2">
    <div class="flex flex-wrap items-center gap-3">
      <span
        data-test-id="waha-connection-state"
        :data-state="state"
        class="px-2 py-0.5 rounded-md text-sm font-medium"
        :class="stateClass"
      >
        {{ stateLabel }}
      </span>
      <span
        v-if="isConnected && connectedAs"
        class="text-sm text-n-slate-11"
      >
        {{ connectedAs }}
      </span>
      <Button
        v-if="state !== 'CONNECTED' && state !== 'LOADING'"
        size="sm"
        icon="i-lucide-qr-code"
        :label="t('INBOX_MGMT.WAHA.CONNECTION.CONNECT')"
        data-test-id="waha-connect"
        @click="openModal"
      />
    </div>

    <Dialog
      ref="dialogRef"
      :title="t('INBOX_MGMT.WAHA.CONNECTION.MODAL_TITLE')"
      :description="t('INBOX_MGMT.WAHA.CONNECTION.MODAL_INSTRUCTIONS')"
      :show-confirm-button="false"
      :cancel-button-label="t('INBOX_MGMT.WAHA.CONNECTION.CLOSE')"
      width="md"
      @close="onModalClose"
    >
      <WahaConnection
        v-if="isModalOpen"
        :inbox-id="inboxId"
        :phone-number="phoneNumber"
        auto-start
        @connected="onConnected"
      />
    </Dialog>
  </div>
</template>
