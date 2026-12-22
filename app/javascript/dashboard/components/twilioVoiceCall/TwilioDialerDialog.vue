<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  useTemplateRef,
  watch,
} from 'vue';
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
import {
  DEFAULT_COUNTRY,
  countryOfNumber,
  countryOptions,
  dialDigitsOf,
  exampleNumber,
  fullNumber,
  nationalOf,
  splitInternational,
} from './dialerCountries';

// Discador: the agent types any number and calls it from one of their
// "Ligação (Twilio)" inboxes. The server decides caller ID, rules and
// permissions (preflight); the browser only picks inbox and number. The call
// goes on in TwilioVoiceCallWidget and is listed in Ligações.
const { t, locale } = useI18n();
const { isDialerOn } = useTwilioDialer();
const { state: callState, dial } = useTwilioVoiceCall();
const { origins, loadOrigins } = useTwilioVoiceOrigins();

const CHECK_DELAY = 400;
// While a call elsewhere blocks this one, the window checks again by itself.
const REFRESH_EVERY = 5000;
const MIN_DIGITS = 8;
const MAX_DIGITS = 20;

const dialogRef = useTemplateRef('dialogRef');
const numberInput = useTemplateRef('numberInput');
const backspaceButton = useTemplateRef('backspaceButton');

const originsLoaded = ref(false);
const originId = ref(null);
// The number without the country code, digits only; the code comes from the
// country picked beside it. It stays here until somebody answers, so closing
// the window or a call that fails does not lose what was typed.
const digits = ref('');
const countryId = ref(DEFAULT_COUNTRY);
// A code typed by hand after a + ("+4"), until it names a country ("+44").
const codeTyped = ref('');
// Picked by the person (or by a number with +): a change of inbox keeps it.
const countryChosen = ref(false);
const lastDialed = ref('');
const preflight = ref(null);
const checking = ref(false);
const checkFailed = ref(false);
const dialError = ref('');
const isOpen = ref(false);
const ending = ref(false);
const endFailed = ref(false);

const selectedOrigin = computed(() =>
  origins.value.find(origin => origin.id === originId.value)
);
const countries = computed(() => countryOptions(locale?.value));
const country = computed(() =>
  countries.value.find(option => option.id === countryId.value)
);
const placeholder = computed(() => exampleNumber(countryId.value));
// The number that is checked and called: code + number, as E.164.
const typedNumber = computed(() => fullNumber(digits.value, countryId.value));
const isComplete = computed(
  () => typedNumber.value.replace(/\D/g, '').length >= MIN_DIGITS
);
// A call of this agent that is not in this tab (another tab or device), or one the server still
// counts as live. The agent sees with whom and can end it here.
const otherCall = computed(
  () => (!callState.active && preflight.value?.live_call) || null
);
const busy = computed(() => !!callState.active || !!otherCall.value);
const otherCallName = computed(
  () => otherCall.value?.contact?.name || otherCall.value?.to_number || ''
);
// When the number called is not just code + what was typed (a trunk 0, or the
// code typed again), the agent sees what is called.
const finalNumber = computed(() => {
  const number = preflight.value?.number;
  const asTyped = `+${dialDigitsOf(countryId.value)}${digits.value}`;
  return number && number !== asTyped ? number : '';
});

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
  if (endFailed.value) return t('TWILIO_VOICE_CALL.DIALER.END_OTHER_ERROR');
  if (otherCall.value && otherCallName.value)
    return t('TWILIO_VOICE_CALL.DIALER.CALL_IN_PROGRESS_WITH', {
      name: otherCallName.value,
    });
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
// A quiet check (refresh) keeps what is on the screen when it fails.
let lastCheck = 0;
const runCheck = async ({ quiet = false } = {}) => {
  lastCheck += 1;
  const check = lastCheck;
  try {
    const { data } = await TwilioVoiceCallsAPI.preflight({
      inboxId: originId.value,
      to: typedNumber.value,
    });
    if (check === lastCheck) preflight.value = data;
  } catch {
    if (check === lastCheck && !quiet) checkFailed.value = true;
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
  endFailed.value = false;
  checking.value = isComplete.value && !!originId.value;
  if (checking.value) scheduleCheck();
};

// Checks the line again without clearing the screen.
const refresh = () => {
  if (!isOpen.value || checking.value || !isComplete.value || !originId.value)
    return Promise.resolve();
  return runCheck({ quiet: true });
};

let refreshTimer = null;
const stopRefresh = () => {
  clearInterval(refreshTimer);
  refreshTimer = null;
};
watch(
  () => isOpen.value && !!otherCall.value,
  waiting => {
    stopRefresh();
    if (waiting) refreshTimer = setInterval(refresh, REFRESH_EVERY);
  }
);
onBeforeUnmount(stopRefresh);

// The call of this tab ended: the line may be free now.
watch(
  () => !!callState.active,
  (active, wasActive) => {
    if (wasActive && !active) refresh();
  }
);

watch(otherCall, call => {
  if (!call) endFailed.value = false;
});

// "Encerrar ligação": ends at the server the call that blocks this one.
const endOtherCall = async () => {
  const callId = otherCall.value?.id;
  if (!callId || ending.value) return;
  ending.value = true;
  endFailed.value = false;
  try {
    await TwilioVoiceCallsAPI.hangup(callId);
    await runCheck({ quiet: true });
  } catch {
    endFailed.value = true;
  } finally {
    ending.value = false;
  }
};

// Without a choice, the country is the one of the inbox that calls.
watch(
  () => countryOfNumber(selectedOrigin.value?.phone_number),
  id => {
    if (!countryChosen.value) countryId.value = id || DEFAULT_COUNTRY;
  },
  { immediate: true }
);

const pickCountry = ({ target }) => {
  countryId.value = target.value;
  countryChosen.value = true;
};

// A full number (+...) also sets the country.
const setInternational = value => {
  const split = splitInternational(value);
  if (!split) return false;
  countryId.value = split.countryId;
  countryChosen.value = true;
  codeTyped.value = '';
  digits.value = onlyDigits(split.national);
  return true;
};

// What the field shows: the code being typed, or the number.
const shownNumber = computed(() => codeTyped.value || digits.value);

const applyTyped = value => {
  const typed = String(value).trim();
  if (typed.startsWith('+')) {
    if (setInternational(typed)) return;
    // No code has fewer digits than this: wait for the next one.
    codeTyped.value = `+${onlyDigits(typed).slice(0, 3)}`;
    digits.value = '';
    return;
  }
  codeTyped.value = '';
  digits.value = onlyDigits(typed);
};

watch([digits, originId, countryId], () => {
  dialError.value = '';
  checkNumber();
});

const onInput = ({ target }) => {
  applyTyped(target.value);
  // What was typed may leave the field as it was: letters, spaces.
  if (target.value !== shownNumber.value) target.value = shownNumber.value;
};
const pressKey = key => applyTyped(`${shownNumber.value}${key}`);
const backspace = () => applyTyped(shownNumber.value.slice(0, -1));
const clearNumber = () => {
  codeTyped.value = '';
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
  pickOrigin(inboxId);
  if (number) {
    codeTyped.value = '';
    const isFull = String(number).trim().startsWith('+');
    if (!(isFull && setInternational(number)))
      digits.value = onlyDigits(nationalOf(number, countryId.value));
  }
  dialogRef.value?.open();
  isOpen.value = true;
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
  const to = preflight.value.number || typedNumber.value;
  lastDialed.value = digits.value;
  dialogRef.value?.close();
  isOpen.value = false;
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
    isOpen.value = false;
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
    @close="isOpen = false"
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
          <div class="flex items-stretch min-w-0 gap-1.5">
            <!-- The native select opens the system list (with search by typing on a
                 computer); over it, only the flag and the code fit on a phone. -->
            <div
              class="relative flex items-center gap-1 px-2 rounded-lg shrink-0 outline outline-1 outline-offset-[-1px] outline-n-weak bg-n-alpha-black2 hover:outline-n-slate-6 has-[:focus-visible]:outline-2 has-[:focus-visible]:outline-n-brand"
              data-test-id="twilio-dialer-country-chip"
            >
              <span aria-hidden="true" class="text-lg leading-none">
                {{ country?.emoji }}
              </span>
              <span
                aria-hidden="true"
                class="text-base tabular-nums text-n-slate-12"
                data-test-id="twilio-dialer-dial-code"
              >
                {{ country?.dialCode }}
              </span>
              <span
                aria-hidden="true"
                class="i-lucide-chevron-down size-3 text-n-slate-11"
              />
              <select
                id="twilio-dialer-country"
                :value="countryId"
                :aria-label="t('TWILIO_VOICE_CALL.DIALER.COUNTRY')"
                :title="t('TWILIO_VOICE_CALL.DIALER.COUNTRY')"
                class="absolute inset-0 !mb-0 !h-full w-full cursor-pointer opacity-0"
                data-test-id="twilio-dialer-country"
                @change="pickCountry"
              >
                <option
                  v-for="option in countries"
                  :key="option.id"
                  :value="option.id"
                >
                  {{ `${option.emoji} ${option.name} (${option.dialCode})` }}
                </option>
              </select>
            </div>
            <div class="relative flex items-center flex-1 min-w-0">
              <input
                id="twilio-dialer-number"
                ref="numberInput"
                :value="shownNumber"
                type="tel"
                inputmode="tel"
                autocomplete="off"
                aria-describedby="twilio-dialer-status"
                :placeholder="placeholder"
                class="!mb-0 w-full !ps-2.5 !pe-9 !text-lg tabular-nums"
                data-test-id="twilio-dialer-number"
                @input="onInput"
              />
              <NextButton
                v-if="shownNumber"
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
            <template v-else-if="finalNumber">
              {{
                t('TWILIO_VOICE_CALL.DIALER.WILL_CALL', { number: finalNumber })
              }}
            </template>
            <template v-else>
              {{ t('TWILIO_VOICE_CALL.DIALER.NUMBER_HELP') }}
            </template>
          </p>
          <NextButton
            v-if="otherCall"
            type="button"
            icon="i-ph-phone-x"
            color="ruby"
            size="sm"
            variant="faded"
            class="self-start"
            :label="t('TWILIO_VOICE_CALL.DIALER.END_OTHER')"
            :is-loading="ending"
            data-test-id="twilio-dialer-end-other"
            @mousedown.prevent
            @click="endOtherCall"
          />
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
