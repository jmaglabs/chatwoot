<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useTimeoutPoll } from '@vueuse/core';
import WhatsappChannelAPI from 'dashboard/api/channel/whatsappChannel';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import ConfirmButton from 'dashboard/components-next/button/ConfirmButton.vue';
import { useAlert } from 'dashboard/composables';

const props = defineProps({
  inboxId: { type: [Number, String], required: true },
  phoneNumber: { type: String, default: '' },
});

const emit = defineEmits(['connected']);

const POLL_INTERVAL = 3000;

const { t } = useI18n();
const STATUS_LABELS = {
  STARTING: () => t('INBOX_MGMT.WAHA.STATUS.STARTING'),
  SCAN_QR_CODE: () => t('INBOX_MGMT.WAHA.STATUS.SCAN_QR_CODE'),
  WORKING: () => t('INBOX_MGMT.WAHA.STATUS.WORKING'),
  FAILED: () => t('INBOX_MGMT.WAHA.STATUS.FAILED'),
  STOPPED: () => t('INBOX_MGMT.WAHA.STATUS.STOPPED'),
  MISSING: () => t('INBOX_MGMT.WAHA.STATUS.MISSING'),
  PASSKEY_REQUIRED: () => t('INBOX_MGMT.WAHA.STATUS.PASSKEY_REQUIRED'),
  PASSKEY_CONFIRMATION_REQUIRED: () =>
    t('INBOX_MGMT.WAHA.STATUS.PASSKEY_CONFIRMATION_REQUIRED'),
};
const session = ref(null);
const loadError = ref('');
const isReconnecting = ref(false);
const isDisconnecting = ref(false);

const status = computed(() => session.value?.status || '');
const isConnected = computed(() => session.value?.connected === true);
const statusLabel = computed(() => {
  if (!status.value) return t('INBOX_MGMT.WAHA.STATUS.LOADING');
  const label = STATUS_LABELS[status.value];
  return label ? label() : status.value;
});
const statusColor = computed(() => {
  if (isConnected.value) return 'teal';
  if (['FAILED', 'STOPPED', 'MISSING'].includes(status.value)) return 'ruby';
  return 'amber';
});
const connectedAs = computed(() =>
  [session.value?.me_name, session.value?.me_phone].filter(Boolean).join(' · ')
);
const errorMessage = computed(
  () => loadError.value || (!isConnected.value && session.value?.last_error)
);

const fetchSession = async () => {
  try {
    const { data } = await WhatsappChannelAPI.getWahaSession(props.inboxId);
    const wasConnected = isConnected.value;
    session.value = data;
    loadError.value = '';
    if (data.connected && !wasConnected) emit('connected', data);
  } catch (error) {
    loadError.value =
      error?.response?.data?.message || t('INBOX_MGMT.WAHA.LOAD_ERROR');
  }
};

const { pause, resume } = useTimeoutPoll(
  async () => {
    await fetchSession();
    if (isConnected.value) pause();
  },
  POLL_INTERVAL,
  { immediate: false }
);

const runAction = async (request, loadingRef, successMessage) => {
  loadingRef.value = true;
  try {
    const { data } = await request(props.inboxId);
    session.value = data;
    loadError.value = '';
    useAlert(successMessage);
    resume();
  } catch (error) {
    useAlert(
      error?.response?.data?.message || t('INBOX_MGMT.WAHA.ACTION_ERROR')
    );
  } finally {
    loadingRef.value = false;
  }
};

const reconnect = () =>
  runAction(
    WhatsappChannelAPI.reconnectWahaSession,
    isReconnecting,
    t('INBOX_MGMT.WAHA.RECONNECT_SUCCESS')
  );

const disconnect = () =>
  runAction(
    WhatsappChannelAPI.disconnectWahaSession,
    isDisconnecting,
    t('INBOX_MGMT.WAHA.DISCONNECT_SUCCESS')
  );

onMounted(async () => {
  await fetchSession();
  if (!isConnected.value) resume();
});

defineExpose({ fetchSession });
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="flex items-center gap-2 text-sm">
      <span class="text-n-slate-11">{{
        t('INBOX_MGMT.WAHA.STATUS_LABEL')
      }}</span>
      <span
        data-test-id="waha-status"
        class="px-2 py-0.5 rounded-md font-medium"
        :class="{
          'bg-n-teal-3 text-n-teal-11': statusColor === 'teal',
          'bg-n-ruby-3 text-n-ruby-11': statusColor === 'ruby',
          'bg-n-amber-3 text-n-amber-11': statusColor === 'amber',
        }"
      >
        {{ statusLabel }}
      </span>
    </div>

    <p v-if="isConnected && connectedAs" class="text-sm text-n-slate-12">
      {{ t('INBOX_MGMT.WAHA.CONNECTED_AS', { account: connectedAs }) }}
    </p>

    <Banner v-if="isConnected && session.phone_mismatch" color="amber">
      {{
        t('INBOX_MGMT.WAHA.PHONE_MISMATCH', {
          expected: phoneNumber,
          linked: session.me_phone,
        })
      }}
    </Banner>

    <Banner v-if="errorMessage" color="ruby">
      {{ errorMessage }}
    </Banner>

    <div v-if="session && session.qr_code" class="flex flex-col gap-2">
      <p class="text-sm text-n-slate-11">
        {{ t('INBOX_MGMT.WAHA.SCAN_INSTRUCTIONS') }}
      </p>
      <img
        :src="session.qr_code"
        :alt="t('INBOX_MGMT.WAHA.QR_ALT')"
        data-test-id="waha-qr"
        class="size-64 rounded-lg border border-n-weak bg-white p-2"
      />
    </div>

    <div class="flex flex-wrap gap-2">
      <Button
        v-if="!isConnected"
        :label="t('INBOX_MGMT.WAHA.RECONNECT')"
        :is-loading="isReconnecting"
        data-test-id="waha-reconnect"
        @click="reconnect"
      />
      <ConfirmButton
        v-if="isConnected"
        :label="t('INBOX_MGMT.WAHA.DISCONNECT')"
        :confirm-label="t('INBOX_MGMT.WAHA.DISCONNECT_CONFIRM')"
        color="slate"
        :is-loading="isDisconnecting"
        data-test-id="waha-disconnect"
        @click="disconnect"
      />
    </div>
  </div>
</template>
