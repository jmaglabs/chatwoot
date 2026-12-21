<script setup>
import { computed, nextTick, onMounted, ref, useTemplateRef, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { onLongPress } from '@vueuse/core';
import { debounce } from '@chatwoot/utils';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import {
  dialerRequest,
  useTwilioDialer,
} from 'dashboard/composables/useTwilioDialer';
import {
  useTwilioVoiceCall,
  useTwilioVoiceOrigins,
} from 'dashboard/composables/useTwilioVoiceCall';
import TwilioDialpad from './TwilioDialpad.vue';

// Discador: the agent types any number and calls it from one of their
// "Ligação (Twilio)" inboxes. The server decides caller ID, rules and
// permissions (preflight); the browser only picks inbox and number. The call
// goes on in TwilioVoiceCallWidget and is listed in Ligações.
const { t } = useI18n();
const { isDialerOn } = useTwilioDialer();
const { state: callState, dial } = useTwilioVoiceCall();
const { origins, loadOrigins } = useTwilioVoiceOrigins();

const CHECK_DELAY = 400;
const MIN_DIGITS = 8;
const MAX_DIGITS = 20;

const dialogRef = useTemplateRef('dialogRef');
const numberInput = useTemplateRef('numberInput');
const backspaceButton = useTemplateRef('backspaceButton');

const originsLoaded = ref(false);
const originId = ref(null);
// Digits only: every number is international, so the + is fixed on the screen.
// It stays here until somebody answers, so closing the window or a call that
// fails does not lose what was typed.
const digits = ref('');
const lastDialed = ref('');
const preflight = ref(null);
const checking = ref(false);
const checkFailed = ref(false);
const dialError = ref('');

const selectedOrigin = computed(() =>
  origins.value.find(origin => origin.id === originId.value)
);
const isComplete = computed(() => digits.value.length >= MIN_DIGITS);
const busy = computed(() => !!callState.active || !!preflight.value?.live_call);

const blockedText = computed(() => {
  const reason = preflight.value?.blocked_reason;
  if (!reason) return '';
  // The text of the conversation speaks of the contact, not of a typed number.
  if (reason === 'invalid_number')
    return t('TWILIO_VOICE_CALL.ERRORS.INVALID_NUMBER');
  return t(`TWILIO_VOICE_CALL.OUTBOUND.BLOCKED.${reason}`);
});
const warning = computed(() => {
  if (blockedText.value) return blockedText.value;
  if (busy.value) return t('TWILIO_VOICE_CALL.OUTBOUND.CALL_IN_PROGRESS');
  if (checkFailed.value) return t('TWILIO_VOICE_CALL.OUTBOUND.LOAD_ERROR');
  return dialError.value
    ? t(`TWILIO_VOICE_CALL.ERRORS.${dialError.value}`)
    : '';
});
const canCall = computed(
  () => !!preflight.value && !blockedText.value && !busy.value
);

const onlyDigits = value =>
  String(value || '')
    .replace(/\D/g, '')
    .slice(0, MAX_DIGITS);

const originLabel = ({ name, phone_number: phone }) =>
  onlyDigits(name) === onlyDigits(phone) ? phone : `${name} (${phone})`;

// Only the answer for the number and inbox of now counts.
let lastCheck = 0;
const runCheck = async () => {
  lastCheck += 1;
  const check = lastCheck;
  try {
    const { data } = await TwilioVoiceCallsAPI.preflight({
      inboxId: originId.value,
      to: `+${digits.value}`,
    });
    if (check === lastCheck) preflight.value = data;
  } catch {
    if (check === lastCheck) checkFailed.value = true;
  } finally {
    if (check === lastCheck) checking.value = false;
  }
};
const scheduleCheck = debounce(() => {
  if (checking.value) runCheck();
}, CHECK_DELAY);

const checkNumber = () => {
  lastCheck += 1;
  preflight.value = null;
  checkFailed.value = false;
  checking.value = isComplete.value && !!originId.value;
  if (checking.value) scheduleCheck();
};

watch([digits, originId], () => {
  dialError.value = '';
  checkNumber();
});

const onInput = ({ target }) => {
  digits.value = onlyDigits(target.value);
  // What was typed may leave the number as it was: letters, spaces, the +.
  if (target.value !== digits.value) target.value = digits.value;
};
const pressKey = key => {
  digits.value = onlyDigits(`${digits.value}${key}`);
};
const backspace = () => {
  digits.value = digits.value.slice(0, -1);
};
const clearNumber = () => {
  digits.value = '';
};
// Holding it clears everything, as on a phone.
onLongPress(backspaceButton, clearNumber);

const pickOrigin = inboxId => {
  const isMine = id => origins.value.some(origin => origin.id === id);
  originId.value =
    [inboxId, originId.value].find(isMine) || origins.value[0]?.id || null;
};

const show = async ({ inboxId, number } = {}) => {
  if (number) digits.value = onlyDigits(number);
  pickOrigin(inboxId);
  dialogRef.value?.open();
  // The state of the line changes while the window is closed.
  checkNumber();
  await loadOrigins({ force: true });
  originsLoaded.value = true;
  pickOrigin(inboxId);
  await nextTick();
  // On a phone the focus would open the system keyboard over the keypad.
  if (!window.matchMedia?.('(pointer: coarse)').matches)
    numberInput.value?.focus();
};

const startCall = async () => {
  if (checkFailed.value) {
    checkNumber();
    return;
  }
  if (!canCall.value) return;
  const inboxId = originId.value;
  const to = preflight.value.number || `+${digits.value}`;
  lastDialed.value = digits.value;
  dialogRef.value?.close();
  const isCalling = await dial({
    inboxId,
    to,
    inboxName: selectedOrigin.value?.name || '',
  });
  // It did not even start to ring: back to the number, with the reason.
  if (isCalling || !callState.dialError || !isDialerOn.value) return;
  await show({ inboxId, number: to });
  dialError.value = callState.dialError;
};

watch(
  () => callState.active?.phase,
  phase => {
    if (phase === 'in_call' && digits.value === lastDialed.value) clearNumber();
  }
);

const followRequest = () => {
  if (!isDialerOn.value) {
    dialogRef.value?.close();
  } else if (dialerRequest.value) {
    show(dialerRequest.value);
    dialerRequest.value = null;
  }
};
onMounted(() => {
  if (dialerRequest.value) followRequest();
  watch([dialerRequest, isDialerOn], followRequest);
});
</script>

<template>
  <Dialog
    ref="dialogRef"
    width="sm"
    overflow-y-auto
    :title="t('TWILIO_VOICE_CALL.DIALER.TITLE')"
    @confirm="startCall"
  >
    <div class="flex flex-col gap-3 min-w-0" data-test-id="twilio-dialer">
      <p
        v-if="!originsLoaded && !origins.length"
        class="mb-0 text-sm text-n-slate-11"
      >
        {{ t('TWILIO_VOICE_CALL.OUTBOUND.LOADING') }}
      </p>
      <p
        v-else-if="!origins.length"
        class="mb-0 text-sm text-n-slate-11"
        data-test-id="twilio-dialer-empty"
      >
        {{ t('TWILIO_VOICE_CALL.DIALER.NO_ORIGINS') }}
      </p>
      <template v-else>
        <div v-if="origins.length > 1" class="flex flex-col gap-1">
          <label
            for="twilio-dialer-origin"
            class="text-xs font-medium text-n-slate-11"
          >
            {{ t('TWILIO_VOICE_CALL.OUTBOUND.ORIGIN') }}
          </label>
          <select
            id="twilio-dialer-origin"
            v-model="originId"
            class="!mb-0 text-sm"
            data-test-id="twilio-dialer-origin"
          >
            <option
              v-for="origin in origins"
              :key="origin.id"
              :value="origin.id"
            >
              {{ originLabel(origin) }}
            </option>
          </select>
        </div>
        <p
          v-else-if="selectedOrigin"
          class="mb-0 text-sm break-words text-n-slate-11"
          data-test-id="twilio-dialer-from"
        >
          {{
            t('TWILIO_VOICE_CALL.DIALER.FROM', {
              origin: originLabel(selectedOrigin),
            })
          }}
        </p>

        <div class="flex flex-col gap-1">
          <label
            for="twilio-dialer-number"
            class="text-xs font-medium text-n-slate-11"
          >
            {{ t('TWILIO_VOICE_CALL.DIALER.NUMBER') }}
          </label>
          <div class="relative flex items-center">
            <span
              aria-hidden="true"
              class="absolute text-lg pointer-events-none start-3 text-n-slate-11"
            >
              {{ t('TWILIO_VOICE_CALL.DIALER.PLUS') }}
            </span>
            <input
              id="twilio-dialer-number"
              ref="numberInput"
              :value="digits"
              type="tel"
              inputmode="tel"
              autocomplete="off"
              aria-describedby="twilio-dialer-status"
              :placeholder="t('TWILIO_VOICE_CALL.DIALER.NUMBER_PLACEHOLDER')"
              class="!mb-0 w-full !ps-7 !pe-11 !text-lg tabular-nums"
              data-test-id="twilio-dialer-number"
              @input="onInput"
            />
            <NextButton
              v-if="digits"
              ref="backspaceButton"
              type="button"
              icon="i-lucide-delete"
              :aria-label="t('TWILIO_VOICE_CALL.DIALER.BACKSPACE')"
              :title="t('TWILIO_VOICE_CALL.DIALER.BACKSPACE')"
              color="slate"
              size="sm"
              variant="ghost"
              class="absolute end-1"
              data-test-id="twilio-dialer-backspace"
              @mousedown.prevent
              @click="backspace"
            />
          </div>
          <!-- One line for the help and for everything the check answers. -->
          <p
            id="twilio-dialer-status"
            role="status"
            class="mb-0 text-xs break-words"
            :class="warning ? 'text-n-amber-11' : 'text-n-slate-11'"
            data-test-id="twilio-dialer-status"
          >
            <template v-if="warning">{{ warning }}</template>
            <template v-else-if="checking">
              {{ t('TWILIO_VOICE_CALL.OUTBOUND.LOADING') }}
            </template>
            <template v-else>
              {{ t('TWILIO_VOICE_CALL.DIALER.NUMBER_HELP') }}
            </template>
          </p>
        </div>

        <!-- Keeps the cursor in the number: Enter calls instead of repeating a key. -->
        <TwilioDialpad
          :hidden-keys="['*', '#']"
          @mousedown.prevent
          @press="pressKey"
        />
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('TWILIO_VOICE_CALL.DIALER.RULES') }}
        </p>
      </template>
    </div>

    <template #footer>
      <div class="flex items-center w-full gap-3">
        <NextButton
          type="button"
          variant="faded"
          color="slate"
          class="shrink-0"
          :label="t('TWILIO_VOICE_CALL.DIALER.CLOSE')"
          data-test-id="twilio-dialer-close"
          @click="dialogRef?.close()"
        />
        <NextButton
          v-if="origins.length"
          type="submit"
          icon="i-ph-phone"
          color="teal"
          class="flex-1"
          :label="t('TWILIO_VOICE_CALL.OUTBOUND.CALL_NOW')"
          :disabled="!canCall && !checkFailed"
          data-test-id="twilio-dialer-call"
        />
      </div>
    </template>
  </Dialog>
</template>
