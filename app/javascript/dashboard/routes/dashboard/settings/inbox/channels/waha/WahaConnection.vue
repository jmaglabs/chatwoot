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
// WhatsApp keeps the first linking code for 60 s and each next one for 20 s. WAHA swaps
// the image by itself; the countdown restarts on every new image and learns the real
// interval from the swaps it sees.
const FIRST_QR_TTL_SECONDS = 60;
const NEXT_QR_TTL_SECONDS = 20;
const MIN_QR_TTL_SECONDS = 10;
const MAX_QR_TTL_SECONDS = 90;
// The screen sees a new image up to one poll late: wait this long past zero before
// asking for a fresh session.
const EXPIRY_GRACE_SECONDS = 6;
// After the last code WhatsApp drops the session; it is restarted this many times per
// screen (about 25 minutes), then rotation stops until "Refresh QR code" is clicked.
const MAX_AUTO_RENEWALS = 10;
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
const qrTtl = ref(FIRST_QR_TTL_SECONDS);
const qrSecondsLeft = ref(FIRST_QR_TTL_SECONDS);
const autoRenewals = ref(0);
let lastRenewAt = 0;
let qrsSinceStart = 0;
let lastQrChangeAt = 0;
let overdueSeconds = 0;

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
const qrTimeLeft = computed(() => {
  const seconds = Math.max(qrSecondsLeft.value, 0);
  return `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
});
const qrProgress = computed(() =>
  Math.round((Math.max(qrSecondsLeft.value, 0) / qrTtl.value) * 100)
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
const restartCountdown = ttl => {
  qrTtl.value = ttl;
  qrSecondsLeft.value = ttl;
  overdueSeconds = 0;
};

// Asks Chatwoot (which talks to WAHA) for a fresh QR code without an alert. A manual
// refresh starts the automatic rotation over.
const renewQr = async ({ manual = false } = {}) => {
  if (isReconnecting.value) return;
  if (manual) autoRenewals.value = 0;
  else if (autoRenewExhausted.value) return;
  else autoRenewals.value += 1;
  lastRenewAt = Date.now();
  qrsSinceStart = 0;
  lastQrChangeAt = 0;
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
    restartCountdown(FIRST_QR_TTL_SECONDS);
  }
};

const refreshQr = () => renewQr({ manual: true });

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
    if (isReconnecting.value) return;
    if (qrSecondsLeft.value > 0) {
      qrSecondsLeft.value -= 1;
      return;
    }
    overdueSeconds += 1;
    if (overdueSeconds >= EXPIRY_GRACE_SECONDS) renewQr();
  },
  1000,
  { immediate: false }
);

const nextQrTtl = () => {
  if (qrsSinceStart === 0) return FIRST_QR_TTL_SECONDS;
  if (qrsSinceStart === 1 || !lastQrChangeAt) return NEXT_QR_TTL_SECONDS;
  // From the third image on, use the interval WAHA really keeps between two codes.
  const measured = Math.round((Date.now() - lastQrChangeAt) / 1000);
  return Math.min(Math.max(measured, MIN_QR_TTL_SECONDS), MAX_QR_TTL_SECONDS);
};

watch(qrCode, (current, previous) => {
  if (!current || current === previous) return;
  restartCountdown(nextQrTtl());
  qrsSinceStart += 1;
  lastQrChangeAt = Date.now();
});

watch(isConnected, connected => {
  if (connected) stopCountdown();
});

const reconnect = () => {
  autoRenewals.value = 0;
  restartCountdown(FIRST_QR_TTL_SECONDS);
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
      <div v-if="autoStart" class="flex flex-col gap-1.5 w-64">
        <div
          class="h-1.5 w-full overflow-hidden rounded-full bg-n-alpha-2"
          role="progressbar"
          aria-valuemin="0"
          :aria-valuemax="qrTtl"
          :aria-valuenow="Math.max(qrSecondsLeft, 0)"
        >
          <div
            data-test-id="waha-qr-progress"
            class="h-full rounded-full transition-all duration-1000 ease-linear"
            :class="qrSecondsLeft > 10 ? 'bg-n-teal-9' : 'bg-n-amber-9'"
            :style="{ width: `${qrProgress}%` }"
          />
        </div>
        <div class="flex items-center justify-between gap-2">
          <p data-test-id="waha-qr-countdown" class="text-sm text-n-slate-11">
            {{
              qrSecondsLeft > 0 && !isReconnecting
                ? t('INBOX_MGMT.WAHA.QR_EXPIRES_IN', { time: qrTimeLeft })
                : t('INBOX_MGMT.WAHA.QR_RENEWING')
            }}
          </p>
          <Button
            :label="t('INBOX_MGMT.WAHA.REFRESH_QR')"
            icon="i-lucide-refresh-cw"
            size="sm"
            link
            :disabled="isReconnecting"
            data-test-id="waha-refresh-qr"
            @click="refreshQr"
          />
        </div>
      </div>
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

    <Button
      v-if="autoStart && !isConnected && !qrCode && !isPreparingQr"
      :label="t('INBOX_MGMT.WAHA.REFRESH_QR')"
      icon="i-lucide-refresh-cw"
      size="sm"
      link
      class="self-start"
      :is-loading="isReconnecting"
      data-test-id="waha-refresh-qr"
      @click="refreshQr"
    />

    <div class="flex flex-wrap gap-2">
      <Button
        v-if="!isConnected && !autoStart"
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
