<script setup>
import { computed, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useIntervalFn, useTimeoutPoll } from '@vueuse/core';
import WhatsappChannelAPI from 'dashboard/api/channel/whatsappChannel';
import Banner from 'dashboard/components-next/banner/Banner.vue';
import Button from 'dashboard/components-next/button/Button.vue';
import ConfirmButton from 'dashboard/components-next/button/ConfirmButton.vue';
import { useAlert } from 'dashboard/composables';

const props = defineProps({
  inboxId: { type: [Number, String], required: true },
  phoneNumber: { type: String, default: '' },
  // Starts the session and shows the QR code without a click, renewing it when it expires.
  autoStart: { type: Boolean, default: false },
});

const emit = defineEmits(['connected']);

const POLL_INTERVAL = 3000;
// WAHA rotates the QR code about every 20 s; the countdown restarts on each new image.
const QR_TTL_SECONDS = 30;
// Automatic renewals per screen. WAHA gives up after a few unread codes, so stop and
// leave the button instead of restarting the session forever.
const MAX_AUTO_RENEWALS = 5;
const NEEDS_START = ['STOPPED', 'FAILED', 'MISSING'];
// WAHA may still report the old status right after a start; give it time before retrying.
const RESTART_COOLDOWN_MS = 10000;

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
const qrSecondsLeft = ref(QR_TTL_SECONDS);
const autoRenewals = ref(0);
let lastRenewAt = 0;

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
const qrCode = computed(() => session.value?.qr_code || '');
const autoRenewExhausted = computed(
  () => autoRenewals.value >= MAX_AUTO_RENEWALS
);
const isPreparingQr = computed(
  () =>
    props.autoStart &&
    !isConnected.value &&
    !qrCode.value &&
    !autoRenewExhausted.value &&
    !loadError.value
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

// Asks Chatwoot (which talks to WAHA) for a fresh QR code without an alert.
const renewQr = async () => {
  if (isReconnecting.value || autoRenewExhausted.value) return;
  autoRenewals.value += 1;
  lastRenewAt = Date.now();
  isReconnecting.value = true;
  try {
    const { data } = await WhatsappChannelAPI.reconnectWahaSession(
      props.inboxId
    );
    session.value = data;
    loadError.value = '';
  } catch (error) {
    loadError.value =
      error?.response?.data?.message || t('INBOX_MGMT.WAHA.ACTION_ERROR');
  } finally {
    isReconnecting.value = false;
    qrSecondsLeft.value = QR_TTL_SECONDS;
  }
};

const startIfNeeded = async () => {
  if (!props.autoStart || !NEEDS_START.includes(status.value)) return;
  if (Date.now() - lastRenewAt < RESTART_COOLDOWN_MS) return;
  await renewQr();
};

const { pause, resume } = useTimeoutPoll(
  async () => {
    await fetchSession();
    if (isConnected.value) pause();
    else await startIfNeeded();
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

const { pause: stopCountdown, resume: startCountdown } = useIntervalFn(
  () => {
    if (!props.autoStart || !qrCode.value || isConnected.value) return;
    if (qrSecondsLeft.value > 0) {
      qrSecondsLeft.value -= 1;
      return;
    }
    renewQr();
  },
  1000,
  { immediate: false }
);

watch(qrCode, (current, previous) => {
  if (current && current !== previous) qrSecondsLeft.value = QR_TTL_SECONDS;
});

watch(isConnected, connected => {
  if (connected) stopCountdown();
});

const reconnect = () => {
  autoRenewals.value = 0;
  qrSecondsLeft.value = QR_TTL_SECONDS;
  return runAction(
    WhatsappChannelAPI.reconnectWahaSession,
    isReconnecting,
    t('INBOX_MGMT.WAHA.RECONNECT_SUCCESS')
  );
};

const disconnect = () =>
  runAction(
    WhatsappChannelAPI.disconnectWahaSession,
    isDisconnecting,
    t('INBOX_MGMT.WAHA.DISCONNECT_SUCCESS')
  );

onMounted(async () => {
  await fetchSession();
  if (isConnected.value) return;
  await startIfNeeded();
  resume();
  if (props.autoStart) startCountdown();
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

    <div v-if="qrCode" class="flex flex-col gap-2">
      <p class="text-sm text-n-slate-11">
        {{ t('INBOX_MGMT.WAHA.SCAN_INSTRUCTIONS') }}
      </p>
      <img
        :src="qrCode"
        :alt="t('INBOX_MGMT.WAHA.QR_ALT')"
        data-test-id="waha-qr"
        class="size-64 rounded-lg border border-n-weak bg-white p-2"
      />
      <p
        v-if="autoStart"
        data-test-id="waha-qr-countdown"
        class="text-sm text-n-slate-11"
      >
        {{
          qrSecondsLeft > 0
            ? t('INBOX_MGMT.WAHA.QR_EXPIRES_IN', { seconds: qrSecondsLeft })
            : t('INBOX_MGMT.WAHA.QR_RENEWING')
        }}
      </p>
    </div>

    <div
      v-else-if="isPreparingQr"
      data-test-id="waha-qr-preparing"
      class="flex items-center justify-center size-64 rounded-lg border border-n-weak text-sm text-n-slate-11"
    >
      {{ t('INBOX_MGMT.WAHA.QR_PREPARING') }}
    </div>

    <Banner
      v-if="autoStart && autoRenewExhausted && !isConnected"
      color="amber"
    >
      {{ t('INBOX_MGMT.WAHA.QR_EXPIRED') }}
    </Banner>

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
