<script setup>
import { computed, onBeforeUnmount, onMounted, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { frontendURL, conversationUrl } from 'dashboard/helper/URLHelper';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import {
  useWhatsappVoiceCall,
  formatCallDuration,
  WHATSAPP_VOICE_CALL_EVENTS,
} from 'dashboard/composables/useWhatsappVoiceCall';

// Incoming WhatsApp call popup (Atender / Recusar) and the call bar (tempo, mudo, encerrar),
// also used for calls the agent makes ("Chamando…" until the customer picks up).
const { t } = useI18n();
const availability = useMapGetter('getCurrentUserAvailability');
const accountId = useMapGetter('getCurrentAccountId');

const {
  state,
  ringingCalls,
  elapsedSeconds,
  answer,
  reject,
  hangUp,
  toggleMute,
  onRinging,
  onUpdated,
  restoreRinging,
  clearError,
} = useWhatsappVoiceCall();

// Only agents marked online get the ringer.
const canRing = computed(() => availability.value === 'online');

const incomingCall = computed(() =>
  state.active ? null : ringingCalls.value[0]
);
const queuedCount = computed(() => Math.max(0, ringingCalls.value.length - 1));
const activeCall = computed(() => state.active?.call);
const isConnecting = computed(() => state.active?.phase === 'connecting');
const isDialing = computed(() => state.active?.phase === 'dialing');
const inCall = computed(() => state.active?.phase === 'in_call');
const timerLabel = computed(() => {
  if (isDialing.value) return t('WHATSAPP_VOICE_CALL.DIALING');
  if (isConnecting.value) return t('WHATSAPP_VOICE_CALL.CONNECTING');
  return formatCallDuration(elapsedSeconds.value);
});

const callerName = call =>
  call?.contact?.name ||
  call?.contact?.phone_number ||
  t('WHATSAPP_VOICE_CALL.UNKNOWN_CALLER');

const conversationLink = call => {
  if (!call?.conversation_id) return '';
  return frontendURL(
    conversationUrl({ accountId: accountId.value, id: call.conversation_id })
  );
};

const handleRinging = call => onRinging(call, { canRing: canRing.value });
const restore = () => restoreRinging({ canRing: canRing.value });

onMounted(() => {
  emitter.on(WHATSAPP_VOICE_CALL_EVENTS.RINGING, handleRinging);
  emitter.on(WHATSAPP_VOICE_CALL_EVENTS.UPDATED, onUpdated);
  // A call that started while the connection was down is still ringing.
  emitter.on(BUS_EVENTS.WEBSOCKET_RECONNECT, restore);
  restore();
});

onBeforeUnmount(() => {
  emitter.off(WHATSAPP_VOICE_CALL_EVENTS.RINGING, handleRinging);
  emitter.off(WHATSAPP_VOICE_CALL_EVENTS.UPDATED, onUpdated);
  emitter.off(BUS_EVENTS.WEBSOCKET_RECONNECT, restore);
});

// The agent came online (or the account finished loading) while a call is ringing.
watch(canRing, isOnline => {
  if (isOnline) restore();
});

watch(
  () => state.error,
  code => {
    if (!code) return;
    useAlert(t(`WHATSAPP_VOICE_CALL.ERRORS.${code}`));
    clearError();
  }
);
</script>

<template>
  <div
    v-if="incomingCall || activeCall"
    class="w-[calc(100vw-2rem)] max-w-80 rounded-xl border border-n-weak bg-n-solid-2 shadow-lg p-4 flex flex-col gap-3"
    role="dialog"
    :aria-label="t('WHATSAPP_VOICE_CALL.TITLE')"
  >
    <template v-if="activeCall">
      <p
        v-if="state.active.outbound"
        class="text-xs font-medium text-n-blue-11 flex items-center gap-1"
      >
        <span class="i-ph-phone-outgoing size-4" />
        {{ t('WHATSAPP_VOICE_CALL.OUTGOING') }}
      </p>
      <div class="flex items-center gap-3">
        <Avatar
          :name="callerName(activeCall)"
          :src="activeCall.contact?.thumbnail"
          :size="40"
          rounded-full
        />
        <div class="min-w-0 flex-1">
          <p class="text-sm font-medium text-n-slate-12 truncate">
            {{ callerName(activeCall) }}
          </p>
          <p class="text-xs text-n-slate-11 truncate">
            {{ activeCall.inbox_name }}
          </p>
        </div>
        <span
          class="text-sm tabular-nums text-n-slate-12"
          data-test-id="whatsapp-call-timer"
        >
          {{ timerLabel }}
        </span>
      </div>
      <div class="flex flex-wrap items-center gap-2">
        <NextButton
          :icon="
            state.active.muted ? 'i-ph-microphone-slash' : 'i-ph-microphone'
          "
          :label="
            state.active.muted
              ? t('WHATSAPP_VOICE_CALL.UNMUTE')
              : t('WHATSAPP_VOICE_CALL.MUTE')
          "
          :disabled="!inCall"
          color="slate"
          size="sm"
          variant="faded"
          data-test-id="whatsapp-call-mute"
          @click="toggleMute"
        />
        <router-link
          v-if="conversationLink(activeCall)"
          :to="conversationLink(activeCall)"
          class="order-last basis-full text-xs text-n-blue-11 hover:underline"
        >
          {{ t('WHATSAPP_VOICE_CALL.OPEN_CONVERSATION') }}
        </router-link>
        <NextButton
          class="ltr:ml-auto rtl:mr-auto"
          icon="i-ph-phone-x"
          :label="
            isDialing
              ? t('WHATSAPP_VOICE_CALL.CANCEL')
              : t('WHATSAPP_VOICE_CALL.END')
          "
          color="ruby"
          size="sm"
          data-test-id="whatsapp-call-end"
          @click="hangUp"
        />
      </div>
    </template>

    <template v-else-if="incomingCall">
      <p class="text-xs font-medium text-n-teal-11 flex items-center gap-1">
        <span class="i-ph-phone-incoming size-4" />
        {{ t('WHATSAPP_VOICE_CALL.INCOMING') }}
      </p>
      <div class="flex items-center gap-3">
        <Avatar
          :name="callerName(incomingCall)"
          :src="incomingCall.contact?.thumbnail"
          :size="40"
          rounded-full
        />
        <div class="min-w-0 flex-1">
          <p
            class="text-sm font-medium text-n-slate-12 break-words"
            data-test-id="whatsapp-call-caller"
          >
            {{ callerName(incomingCall) }}
          </p>
          <p
            v-if="
              incomingCall.contact?.phone_number && incomingCall.contact?.name
            "
            class="text-xs text-n-slate-11 truncate"
          >
            {{ incomingCall.contact.phone_number }}
          </p>
        </div>
      </div>
      <p
        v-if="incomingCall.inbox_name"
        class="text-xs text-n-slate-11 rounded-lg bg-n-alpha-2 px-2.5 py-2 break-words"
        data-test-id="whatsapp-call-inbox"
      >
        {{ t('WHATSAPP_VOICE_CALL.RECEIVING_ON') }}
        <span class="font-medium text-n-slate-12">
          {{ incomingCall.inbox_name }}
        </span>
      </p>
      <p v-if="queuedCount" class="text-xs text-n-slate-11">
        {{ t('WHATSAPP_VOICE_CALL.MORE_WAITING', { count: queuedCount }) }}
      </p>
      <div class="flex gap-2">
        <NextButton
          class="flex-1"
          icon="i-ph-phone-x"
          :label="t('WHATSAPP_VOICE_CALL.REJECT')"
          color="ruby"
          size="sm"
          variant="faded"
          data-test-id="whatsapp-call-reject"
          @click="reject(incomingCall)"
        />
        <NextButton
          class="flex-1"
          icon="i-ph-phone"
          :label="t('WHATSAPP_VOICE_CALL.ANSWER')"
          color="teal"
          size="sm"
          data-test-id="whatsapp-call-answer"
          @click="answer(incomingCall)"
        />
      </div>
    </template>
  </div>
</template>
