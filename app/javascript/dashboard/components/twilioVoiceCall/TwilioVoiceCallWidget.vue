<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { emitter } from 'shared/helpers/mitt';
import { frontendURL, conversationUrl } from 'dashboard/helper/URLHelper';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TwilioDialpad from './TwilioDialpad.vue';
import { formatCallDuration } from 'dashboard/composables/useWhatsappVoiceCall';
import {
  useTwilioVoiceCall,
  TWILIO_VOICE_CALL_EVENTS,
} from 'dashboard/composables/useTwilioVoiceCall';

// "Ligação (Twilio)": popup of a received call (Atender / Ignorar) and the call bar
// (tempo, mudo, teclado, encerrar), also used for calls the agent makes ("Chamando…").
const { t } = useI18n();
const availability = useMapGetter('getCurrentUserAvailability');
const accountId = useMapGetter('getCurrentAccountId');

const {
  state,
  ringingCalls,
  elapsedSeconds,
  answer,
  dismiss,
  hangUp,
  toggleMute,
  sendDigit,
  onRinging,
  onUpdated,
  restoreRinging,
  clearError,
} = useTwilioVoiceCall();

// Only agents marked online get the ringer.
const canRing = computed(() => availability.value === 'online');

const incomingCall = computed(() =>
  state.active ? null : ringingCalls.value[0]
);
const queuedCount = computed(() => Math.max(0, ringingCalls.value.length - 1));
const activeCall = computed(() => state.active?.call);
const isOutbound = computed(() => !!state.active?.outbound);
const inCall = computed(() => state.active?.phase === 'in_call');
const isDialing = computed(() => state.active?.phase === 'dialing');
// Teclado: tones for the customer's phone menu, only once the call is connected.
const showKeypad = ref(false);
watch(inCall, connected => {
  if (!connected) showKeypad.value = false;
});

const timerLabel = computed(() => {
  if (isDialing.value) return t('TWILIO_VOICE_CALL.DIALING');
  if (state.active?.phase === 'connecting') {
    return t('TWILIO_VOICE_CALL.CONNECTING');
  }
  return formatCallDuration(elapsedSeconds.value);
});

const callNumber = call =>
  call?.direction === 'inbound' || (!call?.to_number && call?.from_number)
    ? call?.from_number
    : call?.to_number;

const callerName = call =>
  call?.contact?.name ||
  call?.contact?.phone_number ||
  callNumber(call) ||
  t('TWILIO_VOICE_CALL.UNKNOWN_CALLER');

const callerNumber = call => {
  const number = call?.contact?.phone_number || callNumber(call);
  return number && number !== callerName(call) ? number : '';
};

const conversationLink = call => {
  if (!call?.conversation_id) return '';
  return frontendURL(
    conversationUrl({ accountId: accountId.value, id: call.conversation_id })
  );
};

const handleRinging = call => onRinging(call, { canRing: canRing.value });

onMounted(() => {
  emitter.on(TWILIO_VOICE_CALL_EVENTS.RINGING, handleRinging);
  emitter.on(TWILIO_VOICE_CALL_EVENTS.UPDATED, onUpdated);
  restoreRinging({ canRing: canRing.value });
});

onBeforeUnmount(() => {
  emitter.off(TWILIO_VOICE_CALL_EVENTS.RINGING, handleRinging);
  emitter.off(TWILIO_VOICE_CALL_EVENTS.UPDATED, onUpdated);
});

watch(
  () => state.error,
  code => {
    if (!code) return;
    useAlert(t(`TWILIO_VOICE_CALL.ERRORS.${code}`));
    clearError();
  }
);
</script>

<template>
  <div
    v-if="incomingCall || activeCall"
    class="w-[calc(100vw-2rem)] max-w-80 rounded-xl border border-n-weak bg-n-solid-2 shadow-lg p-4 flex flex-col gap-3"
    role="dialog"
    :aria-label="t('TWILIO_VOICE_CALL.TITLE')"
    data-test-id="twilio-call-widget"
  >
    <template v-if="activeCall">
      <p
        class="text-xs font-medium flex items-center gap-1"
        :class="isOutbound ? 'text-n-blue-11' : 'text-n-teal-11'"
      >
        <span
          class="size-4 shrink-0"
          :class="isOutbound ? 'i-ph-phone-outgoing' : 'i-ph-phone-incoming'"
        />
        <span class="min-w-0 break-words">
          {{
            isOutbound
              ? t('TWILIO_VOICE_CALL.OUTGOING')
              : t('TWILIO_VOICE_CALL.IN_CALL')
          }}
        </span>
      </p>
      <div class="flex items-center gap-3">
        <Avatar
          :name="callerName(activeCall)"
          :src="activeCall.contact?.thumbnail"
          :size="40"
          rounded-full
        />
        <div class="min-w-0 flex-1">
          <p class="text-sm font-medium text-n-slate-12 break-words">
            {{ callerName(activeCall) }}
          </p>
          <p class="text-xs text-n-slate-11 break-words">
            {{ activeCall.inbox_name }}
          </p>
        </div>
        <span
          class="text-sm tabular-nums text-n-slate-12 shrink-0"
          data-test-id="twilio-call-timer"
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
              ? t('TWILIO_VOICE_CALL.UNMUTE')
              : t('TWILIO_VOICE_CALL.MUTE')
          "
          :disabled="!inCall && !isOutbound"
          color="slate"
          size="sm"
          variant="faded"
          data-test-id="twilio-call-mute"
          @click="toggleMute"
        />
        <NextButton
          v-if="inCall"
          icon="i-ph-dots-nine"
          :label="
            showKeypad
              ? t('TWILIO_VOICE_CALL.HIDE_KEYPAD')
              : t('TWILIO_VOICE_CALL.KEYPAD')
          "
          :aria-expanded="showKeypad ? 'true' : 'false'"
          color="slate"
          size="sm"
          variant="faded"
          data-test-id="twilio-call-keypad-toggle"
          @click="showKeypad = !showKeypad"
        />
        <router-link
          v-if="conversationLink(activeCall)"
          :to="conversationLink(activeCall)"
          class="text-xs text-n-blue-11 hover:underline"
        >
          {{ t('TWILIO_VOICE_CALL.OPEN_CONVERSATION') }}
        </router-link>
        <NextButton
          class="ltr:ml-auto rtl:mr-auto"
          icon="i-ph-phone-x"
          :label="
            isDialing
              ? t('TWILIO_VOICE_CALL.CANCEL')
              : t('TWILIO_VOICE_CALL.END')
          "
          color="ruby"
          size="sm"
          data-test-id="twilio-call-end"
          @click="hangUp"
        />
      </div>
      <div v-if="inCall && showKeypad" class="flex flex-col gap-2">
        <p
          class="min-h-5 text-center text-sm tabular-nums tracking-widest text-n-slate-12 break-all"
          data-test-id="twilio-call-digits"
          aria-live="polite"
        >
          {{ state.active.digits || '' }}
        </p>
        <TwilioDialpad size="sm" @press="sendDigit" />
      </div>
    </template>

    <template v-else-if="incomingCall">
      <p class="text-xs font-medium text-n-teal-11 flex items-center gap-1">
        <span class="i-ph-phone-incoming size-4 shrink-0" />
        <span class="min-w-0 break-words">{{
          t('TWILIO_VOICE_CALL.INCOMING')
        }}</span>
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
            data-test-id="twilio-call-caller"
          >
            {{ callerName(incomingCall) }}
          </p>
          <p
            v-if="callerNumber(incomingCall)"
            class="text-xs text-n-slate-11 break-words"
          >
            {{ callerNumber(incomingCall) }}
          </p>
          <p class="text-xs text-n-slate-11 break-words">
            {{ incomingCall.inbox_name }}
          </p>
        </div>
      </div>
      <p v-if="queuedCount" class="text-xs text-n-slate-11">
        {{ t('TWILIO_VOICE_CALL.MORE_WAITING', { count: queuedCount }) }}
      </p>
      <div class="flex gap-2">
        <NextButton
          class="flex-1"
          icon="i-ph-bell-slash"
          :label="t('TWILIO_VOICE_CALL.DISMISS')"
          color="slate"
          size="sm"
          variant="faded"
          data-test-id="twilio-call-dismiss"
          @click="dismiss(incomingCall)"
        />
        <NextButton
          class="flex-1"
          icon="i-ph-phone"
          :label="t('TWILIO_VOICE_CALL.ANSWER')"
          color="teal"
          size="sm"
          data-test-id="twilio-call-answer"
          @click="answer(incomingCall)"
        />
      </div>
    </template>
  </div>
</template>
