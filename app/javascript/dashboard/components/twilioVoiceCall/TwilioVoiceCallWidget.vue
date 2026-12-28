<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useMapGetter } from 'dashboard/composables/store';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { CALL_LOG_ROUTE } from 'dashboard/routes/dashboard/callLog/callLog.routes';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TwilioDialpad from './TwilioDialpad.vue';
import TwilioTransferPanel from './TwilioTransferPanel.vue';
import { formatCallDuration } from 'dashboard/composables/useWhatsappVoiceCall';
import {
  useTwilioVoiceCall,
  TWILIO_VOICE_CALL_EVENTS,
} from 'dashboard/composables/useTwilioVoiceCall';

// "Ligação (Twilio)": popup of a received call (Atender / Ignorar) and the call bar
// (tempo, mudo, teclado, transferir, encerrar), also used for calls the agent makes ("Chamando…").
// It rings whatever the agent's status is (online, busy or offline): the server picks who is called.
const { t } = useI18n();
const accountId = useMapGetter('getCurrentAccountId');
const currentUserId = useMapGetter('getCurrentUserID');

const {
  state,
  ringingCalls,
  elapsedSeconds,
  answer,
  dismiss,
  hangUp,
  toggleMute,
  transfer,
  sendDigit,
  onRinging,
  onUpdated,
  restoreRinging,
  clearError,
} = useTwilioVoiceCall();

const incomingCall = computed(() =>
  state.active ? null : ringingCalls.value[0]
);
const queuedCount = computed(() => Math.max(0, ringingCalls.value.length - 1));
const activeCall = computed(() => state.active?.call);
const isOutbound = computed(() => !!state.active?.outbound);
const inCall = computed(() => state.active?.phase === 'in_call');
const isDialing = computed(() => state.active?.phase === 'dialing');
// Teclado (tones for the customer's phone menu) or Transferir, one at a time and
// only once the call is connected.
const openPanel = ref('');
const showKeypad = computed(() => inCall.value && openPanel.value === 'keypad');
const showTransfer = computed(
  () => inCall.value && openPanel.value === 'transfer'
);
// On a short screen (phone sideways) the panel opens below the visible part.
const panelRef = ref(null);
const revealPanel = async () => {
  await nextTick();
  panelRef.value?.scrollIntoView?.({ block: 'nearest' });
};
const togglePanel = panel => {
  openPanel.value = openPanel.value === panel ? '' : panel;
  revealPanel();
};
watch(inCall, connected => {
  if (!connected) openPanel.value = '';
});

const transferTo = async agent => {
  if (await transfer(agent.id)) {
    useAlert(t('TWILIO_VOICE_CALL.TRANSFER.DONE', { name: agent.name }));
  }
};

// What rings: a customer, a colleague's transfer, or the agent's own transfer back.
const incomingTitle = computed(() => {
  const pending = incomingCall.value?.transfer;
  if (!pending) return t('TWILIO_VOICE_CALL.INCOMING');
  const name = pending.from_agent_name || '-';
  if (!pending.returned)
    return t('TWILIO_VOICE_CALL.TRANSFER.INCOMING', { name });
  return pending.declined
    ? t('TWILIO_VOICE_CALL.TRANSFER.RETURNED_DECLINED', { name })
    : t('TWILIO_VOICE_CALL.TRANSFER.RETURNED', { name });
});
const dismissLabel = computed(() => {
  const pending = incomingCall.value?.transfer;
  if (!pending) return t('TWILIO_VOICE_CALL.DISMISS');
  return pending.returned
    ? t('TWILIO_VOICE_CALL.END')
    : t('TWILIO_VOICE_CALL.TRANSFER.DECLINE');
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

// The window of the call over "Ligações": a phone call never opens as a conversation.
const callLink = call =>
  call?.id
    ? {
        name: CALL_LOG_ROUTE,
        params: { accountId: accountId.value },
        query: { call: String(call.id) },
      }
    : null;

const handleUpdated = call => onUpdated(call, { agentId: currentUserId.value });

onMounted(() => {
  emitter.on(TWILIO_VOICE_CALL_EVENTS.RINGING, onRinging);
  emitter.on(TWILIO_VOICE_CALL_EVENTS.UPDATED, handleUpdated);
  // A call that started while the connection was down is still ringing.
  emitter.on(BUS_EVENTS.WEBSOCKET_RECONNECT, restoreRinging);
  restoreRinging();
});

onBeforeUnmount(() => {
  emitter.off(TWILIO_VOICE_CALL_EVENTS.RINGING, onRinging);
  emitter.off(TWILIO_VOICE_CALL_EVENTS.UPDATED, handleUpdated);
  emitter.off(BUS_EVENTS.WEBSOCKET_RECONNECT, restoreRinging);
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
    class="w-[calc(100vw-2rem)] max-w-80 max-h-[calc(100dvh-2rem)] overflow-y-auto rounded-xl border border-n-weak bg-n-solid-2 shadow-lg p-4 flex flex-col gap-3 [&>*]:shrink-0"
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
          @click="togglePanel('keypad')"
        />
        <NextButton
          v-if="inCall"
          icon="i-ph-phone-transfer"
          :label="t('TWILIO_VOICE_CALL.TRANSFER.BUTTON')"
          :aria-expanded="showTransfer ? 'true' : 'false'"
          :is-loading="!!state.active.transferring"
          color="slate"
          size="sm"
          variant="faded"
          data-test-id="twilio-call-transfer-toggle"
          @click="togglePanel('transfer')"
        />
        <router-link
          v-if="callLink(activeCall)"
          :to="callLink(activeCall)"
          class="text-xs text-n-blue-11 hover:underline"
          data-test-id="twilio-call-details"
        >
          {{ t('TWILIO_VOICE_CALL.OPEN_DETAILS') }}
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
      <div v-if="showTransfer" ref="panelRef">
        <TwilioTransferPanel
          :call-id="activeCall.id"
          :disabled="!!state.active.transferring"
          @loaded="revealPanel"
          @select="transferTo"
        />
      </div>
      <div v-else-if="showKeypad" ref="panelRef" class="flex flex-col gap-2">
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
        <span
          class="min-w-0 break-words"
          data-test-id="twilio-call-incoming-title"
        >
          {{ incomingTitle }}
        </span>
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
          <p
            v-if="incomingCall.menu_choice"
            class="text-xs text-n-slate-12 break-words"
            data-test-id="twilio-call-menu-choice"
          >
            {{
              t('CALL_MENUS.CALL.CHOSE', { choice: incomingCall.menu_choice })
            }}
          </p>
        </div>
      </div>
      <p v-if="queuedCount" class="text-xs text-n-slate-11">
        {{ t('TWILIO_VOICE_CALL.MORE_WAITING', { count: queuedCount }) }}
      </p>
      <div class="flex gap-2">
        <NextButton
          class="flex-1"
          :icon="
            incomingCall.transfer?.returned ? 'i-ph-phone-x' : 'i-ph-bell-slash'
          "
          :label="dismissLabel"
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
