<script setup>
import { computed, onBeforeUnmount, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import NextButton from 'dashboard/components-next/button/Button.vue';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import {
  applyRealtimeEvent,
  connectRealtime,
  createTestState,
  usageReport,
} from './twilioVoiceAiTest';

// "Testar no navegador": the administrator talks to the AI of the inbox with the computer microphone,
// with the saved settings, also while the AI is off. The cost goes to "Uso da IA" (voice_call_test).
const props = defineProps({
  inboxId: { type: Number, required: true },
});

const { t } = useI18n();

// Literal keys (no dynamic i18n keys); unknown codes show the general error.
const ERRORS = {
  ai_off: () => t('TWILIO_VOICE_CALL.AI.TEST.ERRORS.AI_OFF'),
  no_agent: () => t('TWILIO_VOICE_CALL.AI.TEST.ERRORS.NO_AGENT'),
  no_key: () => t('TWILIO_VOICE_CALL.AI.TEST.ERRORS.NO_KEY'),
  custom_endpoint: () => t('TWILIO_VOICE_CALL.AI.TEST.ERRORS.CUSTOM_ENDPOINT'),
  over_budget: () => t('TWILIO_VOICE_CALL.AI.TEST.ERRORS.OVER_BUDGET'),
  microphone: () => t('TWILIO_VOICE_CALL.AI.TEST.ERRORS.MICROPHONE'),
};
// Time to hear the goodbye before the test closes.
const GOODBYE_MS = 2500;

const status = ref('idle');
const error = ref('');
const elapsed = ref(0);
const maxSeconds = ref(0);
const state = ref(createTestState());
const audio = ref(null);
let connection = null;
let session = null;
let timer = null;
let closing = null;

const busy = computed(() => ['connecting', 'live'].includes(status.value));
const clock = seconds =>
  `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`;
const result = computed(() => {
  if (state.value.outcome === 'handoff') {
    return t('TWILIO_VOICE_CALL.AI.TEST.HANDOFF', {
      summary: state.value.summary || '-',
    });
  }
  if (state.value.outcome === 'ended') {
    return t('TWILIO_VOICE_CALL.AI.TEST.END_CALL', {
      summary: state.value.summary || '-',
    });
  }
  return status.value === 'limit' ? t('TWILIO_VOICE_CALL.AI.TEST.LIMIT') : '';
});

const report = async () => {
  if (!session) return;
  const { test_token: testToken } = session;
  session = null;
  try {
    await TwilioVoiceCallsAPI.finishAiTest(props.inboxId, {
      testToken,
      usage: usageReport(state.value),
    });
  } catch (e) {
    // The cost of a test that could not be reported is not shown.
  }
};

const stop = async (finalStatus = 'ended') => {
  clearInterval(timer);
  clearTimeout(closing);
  timer = null;
  closing = null;
  connection?.close();
  connection = null;
  if (busy.value) status.value = finalStatus;
  await report();
};

const onEvent = (event, send) => {
  applyRealtimeEvent(state.value, event).forEach(send);
  if (state.value.done && !closing) {
    closing = setTimeout(() => stop('ended'), GOODBYE_MS);
  }
};

const tick = () => {
  elapsed.value += 1;
  if (elapsed.value >= maxSeconds.value) stop('limit');
};

const start = async () => {
  error.value = '';
  elapsed.value = 0;
  status.value = 'connecting';
  let stream;
  try {
    stream = await navigator.mediaDevices.getUserMedia({ audio: true });
  } catch (e) {
    status.value = 'idle';
    error.value = ERRORS.microphone();
    return;
  }
  try {
    const { data } = await TwilioVoiceCallsAPI.startAiTest(props.inboxId);
    session = data;
    state.value = createTestState(data);
    maxSeconds.value = data.max_seconds;
    connection = await connectRealtime({
      clientSecret: data.client_secret,
      stream,
      audioElement: audio.value,
      onEvent,
      onOpen: send => send({ type: 'response.create', response: data.opening }),
    });
    status.value = 'live';
    timer = setInterval(tick, 1000);
  } catch (e) {
    stream.getTracks().forEach(track => track.stop());
    const code = e?.response?.data?.error;
    error.value = (
      ERRORS[code] || (() => t('TWILIO_VOICE_CALL.AI.TEST.ERROR'))
    )();
    status.value = 'idle';
    connection?.close();
    connection = null;
    await report();
  }
};

onBeforeUnmount(() => stop());
</script>

<template>
  <div
    class="flex flex-col gap-3 rounded-xl border border-n-weak p-4"
    data-test-id="twilio-voice-ai-test"
  >
    <div class="flex flex-col gap-1 min-w-0">
      <span class="text-sm font-medium text-n-slate-12">
        {{ t('TWILIO_VOICE_CALL.AI.TEST.TITLE') }}
      </span>
      <span class="text-sm text-n-slate-11 break-words">
        {{ t('TWILIO_VOICE_CALL.AI.TEST.HELP') }}
      </span>
    </div>

    <div class="flex flex-wrap items-center gap-3">
      <NextButton
        v-if="!busy"
        type="button"
        :label="t('TWILIO_VOICE_CALL.AI.TEST.START')"
        icon="i-lucide-mic"
        faded
        data-test-id="twilio-voice-ai-test-start"
        @click="start"
      />
      <NextButton
        v-else
        type="button"
        ruby
        :label="t('TWILIO_VOICE_CALL.AI.TEST.STOP')"
        icon="i-ph-phone-x"
        :is-loading="status === 'connecting'"
        data-test-id="twilio-voice-ai-test-stop"
        @click="stop()"
      />
      <span v-if="status === 'connecting'" class="text-sm text-n-slate-11">
        {{ t('TWILIO_VOICE_CALL.AI.TEST.CONNECTING') }}
      </span>
      <span
        v-else-if="status === 'live'"
        class="text-sm text-n-slate-12"
        data-test-id="twilio-voice-ai-test-live"
      >
        {{
          t('TWILIO_VOICE_CALL.AI.TEST.LIVE', {
            time: clock(elapsed),
            max: clock(maxSeconds),
          })
        }}
      </span>
    </div>

    <p
      v-if="error"
      class="mb-0 text-sm text-n-ruby-11 break-words"
      data-test-id="twilio-voice-ai-test-error"
    >
      {{ error }}
    </p>
    <p
      v-if="result && !busy"
      class="mb-0 text-sm text-n-slate-12 break-words"
      data-test-id="twilio-voice-ai-test-result"
    >
      {{ result }}
    </p>

    <ul
      v-if="state.transcript.length"
      class="flex flex-col gap-1 mb-0 max-h-60 overflow-y-auto text-sm"
      data-test-id="twilio-voice-ai-test-transcript"
    >
      <li
        v-for="(line, index) in state.transcript"
        :key="index"
        class="break-words text-n-slate-12"
      >
        <span class="font-medium">
          {{
            `${
              line.speaker === 'ai'
                ? t('TWILIO_VOICE_CALL.AI.TEST.AI')
                : t('TWILIO_VOICE_CALL.AI.TEST.YOU')
            }:`
          }}
        </span>
        {{ line.text }}
      </li>
    </ul>

    <!-- eslint-disable-next-line vuejs-accessibility/media-has-caption -->
    <audio ref="audio" autoplay class="hidden" />
  </div>
</template>
