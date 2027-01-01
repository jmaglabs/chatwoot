<script setup>
import { computed, onBeforeUnmount, onMounted, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import CrmAiVoiceTalkAPI from 'dashboard/api/crmAiVoiceTalk';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import {
  formatUsd,
  localeTag,
  providerName,
} from '../../../settings/crmAi/helpers';
import { useReadAloud } from '../composables/useReadAloud';
import { useVoiceRecorder } from '../composables/useVoiceRecorder';
import { plainText } from '../helpers';

// Conversa por voz with the Agente geral: tap the button (or hold the space
// bar), speak, and the answer is read aloud. What is said and answered stays in
// the chat, with its approve buttons.
const props = defineProps({
  // Asks the Agente geral and resolves with its answer (null when it failed).
  send: { type: Function, required: true },
  // The chat is waiting for an answer.
  busy: { type: Boolean, default: false },
});

const { t, locale } = useI18n();

const VOICE_KEY = 'crm_ai_voice_talk_voice';
// Codes of the API that have their own message.
const ERRORS = {
  disabled: () => t('CRM_AI_TEAM.VOICE.ERROR.DISABLED'),
  provider_missing: () => t('CRM_AI_TEAM.VOICE.ERROR.PROVIDER_MISSING'),
  over_budget: () => t('CRM_AI_TEAM.VOICE.ERROR.OVER_BUDGET'),
  audio_not_accepted: () => t('CRM_AI_TEAM.VOICE.ERROR.AUDIO_NOT_ACCEPTED'),
  audio_format: () => t('CRM_AI_TEAM.VOICE.ERROR.AUDIO_FORMAT'),
  audio_too_big: () => t('CRM_AI_TEAM.VOICE.ERROR.TOO_LONG'),
  audio_too_long: () => t('CRM_AI_TEAM.VOICE.ERROR.TOO_LONG'),
  no_speech: () => t('CRM_AI_TEAM.VOICE.ERROR.NO_SPEECH'),
  no_mic: () => t('CRM_AI_TEAM.VOICE.ERROR.NO_MIC'),
  paid_voice: () => t('CRM_AI_TEAM.VOICE.ERROR.PAID_VOICE'),
  no_voice: () => t('CRM_AI_TEAM.VOICE.ERROR.NO_VOICE'),
};
const errorText = code =>
  ERRORS[code]?.() || t('CRM_AI_TEAM.VOICE.ERROR.FAILED');

const options = ref(null);
const loadFailed = ref(false);
const error = ref('');
const heard = ref('');
// 'hearing': the audio is being turned into text; 'thinking': the agent answers;
// 'voicing': the paid voice of the answer is being generated.
const step = ref('');
const voiceId = ref('');
const lastReply = ref(null);
const micButton = ref(null);
// The paid audio of the last answer, per voice, as it was asked for: asking
// again, before or after it arrives, does not charge again.
const speeches = new Map();
// Changes when a turn is dropped: what comes back late is ignored.
let turn = 0;
let holdingSpace = false;

const reader = useReadAloud();
const { isSpeaking } = reader;

const voices = computed(() => options.value?.voices || []);
const paidVoice = computed(() =>
  voices.value.find(voice => String(voice.agent_id) === voiceId.value)
);
const voiceLabel = voice => {
  const values = {
    agent: voice.agent_name,
    provider: providerName(voice.provider),
  };
  return voice.price_per_thousand_cents
    ? t('CRM_AI_TEAM.VOICE.PAID_PRICE', {
        ...values,
        price: formatUsd(voice.price_per_thousand_cents, locale.value),
      })
    : t('CRM_AI_TEAM.VOICE.PAID', values);
};
const costText = computed(() => {
  const price = options.value?.price_per_minute_cents;
  return price
    ? t('CRM_AI_TEAM.VOICE.COST_PRICE', {
        price: formatUsd(price, locale.value),
      })
    : t('CRM_AI_TEAM.VOICE.COST');
});

const paidSpeech = (reply, voice) => {
  const key = `${reply.id}-${voice.agent_id}`;
  if (!speeches.has(key)) {
    const request = CrmAiVoiceTalkAPI.speak(reply.id, voice.agent_id)
      .then(({ data }) => data)
      .catch(requestError => {
        speeches.delete(key);
        throw requestError;
      });
    speeches.set(key, request);
  }
  return speeches.get(key);
};

// Nothing else is read: an audio still being generated is not played.
const dropVoice = () => {
  if (step.value === 'voicing') {
    turn += 1;
    step.value = '';
  }
  reader.stop();
};

const readAloud = async reply => {
  error.value = '';
  const text = plainText(reply.content);
  const voice = paidVoice.value;
  if (voice && Number.isInteger(reply.id)) {
    const current = turn;
    step.value = 'voicing';
    let audio = null;
    try {
      audio = await paidSpeech(reply, voice);
    } catch (requestError) {
      // The browser voice reads it below.
    }
    if (current !== turn) return;
    step.value = '';
    if (audio && (await reader.play(audio))) return;
    if (current !== turn) return;
    error.value = 'paid_voice';
  }
  if (!reader.speakWithBrowser(text, localeTag(locale.value)))
    error.value = 'no_voice';
};

const onAudio = async blob => {
  if (!blob) {
    error.value = 'no_speech';
    return;
  }
  turn += 1;
  const current = turn;
  step.value = 'hearing';
  try {
    const { data } = await CrmAiVoiceTalkAPI.transcribe(blob);
    if (current !== turn) return;
    heard.value = data.text;
    step.value = 'thinking';
    const reply = await props.send(data.text);
    if (current !== turn || !reply) return;
    step.value = '';
    speeches.clear();
    lastReply.value = reply;
    await readAloud(reply);
  } catch (requestError) {
    if (current === turn)
      error.value = requestError.response?.data?.error_code || 'failed';
  } finally {
    if (current === turn) step.value = '';
  }
};

const recorder = useVoiceRecorder({
  maxSeconds: () => options.value?.max_seconds || 60,
  onAudio,
});
const { isRecording } = recorder;

const state = computed(() => {
  if (isRecording.value) return 'listening';
  if (step.value) return step.value;
  if (props.busy) return 'thinking';
  return isSpeaking.value ? 'speaking' : 'idle';
});
const STATE_TEXTS = {
  idle: () => t('CRM_AI_TEAM.VOICE.STATE.IDLE'),
  listening: () => t('CRM_AI_TEAM.VOICE.STATE.LISTENING'),
  hearing: () => t('CRM_AI_TEAM.VOICE.STATE.HEARING'),
  thinking: () => t('CRM_AI_TEAM.VOICE.STATE.THINKING'),
  voicing: () => t('CRM_AI_TEAM.VOICE.STATE.VOICING'),
  speaking: () => t('CRM_AI_TEAM.VOICE.STATE.SPEAKING'),
};
const micDisabled = computed(
  () =>
    !options.value ||
    Boolean(options.value.blocked) ||
    ['hearing', 'thinking'].includes(state.value)
);

const start = async () => {
  if (micDisabled.value || isRecording.value) return;
  error.value = '';
  dropVoice();
  reader.prime(Boolean(paidVoice.value));
  if (!(await recorder.start())) error.value = 'no_mic';
};
const stop = () => recorder.stop();
const toggle = () => (isRecording.value ? stop() : start());

// Drops what is being recorded or heard: nothing goes to the agent.
const cancel = () => {
  turn += 1;
  holdingSpace = false;
  step.value = '';
  recorder.cancel();
};
const reset = () => {
  cancel();
  reader.stop();
  speeches.clear();
  error.value = '';
  heard.value = '';
  lastReply.value = null;
};
defineExpose({ reset });

// Space typed in a field, or pressing another button, is not a turn.
const isOtherControl = target =>
  target !== micButton.value?.$el &&
  Boolean(
    target?.closest?.(
      'input, textarea, select, button, a, [contenteditable="true"], [role="dialog"]'
    )
  );
const onKeydown = event => {
  if (event.code !== 'Space') return;
  if (holdingSpace) {
    event.preventDefault();
    return;
  }
  if (event.ctrlKey || event.metaKey || event.altKey) return;
  if (isOtherControl(event.target)) return;
  event.preventDefault();
  if (event.repeat || micDisabled.value) return;
  holdingSpace = true;
  start();
};
const onKeyup = event => {
  if (event.code !== 'Space' || !holdingSpace) return;
  event.preventDefault();
  holdingSpace = false;
  stop();
};
const onBlur = () => {
  if (holdingSpace) cancel();
};

// A replay asked while the browser was still giving the microphone is dropped
// too: the answer would be heard as the person speaking.
watch(isRecording, recording => {
  if (recording) dropVoice();
});

watch(voiceId, value => {
  dropVoice();
  try {
    window.localStorage.setItem(VOICE_KEY, value);
  } catch (storageError) {
    // Without storage the choice lasts while the screen is open.
  }
});

const load = async () => {
  loadFailed.value = false;
  try {
    const { data } = await CrmAiVoiceTalkAPI.getStatus();
    options.value = data;
    let saved = '';
    try {
      saved = window.localStorage.getItem(VOICE_KEY) || '';
    } catch (storageError) {
      saved = '';
    }
    // A paid voice only stays chosen while it exists.
    if (data.voices?.some(voice => String(voice.agent_id) === saved))
      voiceId.value = saved;
  } catch (requestError) {
    loadFailed.value = true;
  }
};

onMounted(() => {
  load();
  window.addEventListener('keydown', onKeydown);
  window.addEventListener('keyup', onKeyup);
  window.addEventListener('blur', onBlur);
});
onBeforeUnmount(() => {
  turn += 1;
  window.removeEventListener('keydown', onKeydown);
  window.removeEventListener('keyup', onKeyup);
  window.removeEventListener('blur', onBlur);
});
</script>

<template>
  <div
    class="flex flex-col items-center min-w-0 gap-2 overflow-y-auto text-center max-h-[45vh]"
    data-testid="ai-voice-talk"
  >
    <p
      v-if="loadFailed"
      role="alert"
      class="m-0 text-sm break-words text-n-ruby-11"
    >
      {{ t('CRM_AI_TEAM.VOICE.LOAD_ERROR') }}
      <button type="button" class="underline" @click="load">
        {{ t('CRM_AI_TEAM.RETRY') }}
      </button>
    </p>
    <Spinner v-else-if="!options" />
    <p
      v-else-if="options.blocked"
      class="w-full p-3 m-0 text-sm break-words rounded-lg bg-n-amber-2 text-n-amber-11"
      data-testid="ai-voice-blocked"
    >
      {{ errorText(options.blocked) }}
    </p>
    <template v-else>
      <Button
        ref="micButton"
        class="shrink-0 !size-16 !rounded-full"
        :color="isRecording ? 'ruby' : 'blue'"
        :icon="isRecording ? 'i-lucide-square' : 'i-lucide-mic'"
        :aria-label="
          isRecording
            ? t('CRM_AI_TEAM.VOICE.STOP_TALKING')
            : t('CRM_AI_TEAM.VOICE.START_TALKING')
        "
        :aria-pressed="isRecording"
        :disabled="micDisabled"
        type="button"
        data-testid="ai-voice-mic"
        @click="toggle"
      />
      <p
        role="status"
        class="m-0 text-sm font-medium break-words text-n-slate-12"
        data-testid="ai-voice-state"
        :data-state="state"
      >
        {{ STATE_TEXTS[state]() }}
      </p>
      <p
        v-if="heard && state !== 'listening'"
        class="m-0 text-xs break-words text-n-slate-11 [overflow-wrap:anywhere]"
        data-testid="ai-voice-heard"
      >
        {{ t('CRM_AI_TEAM.VOICE.YOU_SAID', { text: heard }) }}
      </p>
      <p
        v-if="error"
        role="alert"
        class="m-0 text-sm break-words text-n-ruby-11"
        data-testid="ai-voice-error"
      >
        {{ errorText(error) }}
      </p>
      <div class="flex flex-wrap justify-center gap-2">
        <Button
          v-if="['listening', 'hearing'].includes(state)"
          :label="t('CRM_AI_TEAM.VOICE.CANCEL')"
          variant="faded"
          color="slate"
          size="xs"
          type="button"
          data-testid="ai-voice-cancel"
          @click="cancel"
        />
        <Button
          v-if="['voicing', 'speaking'].includes(state)"
          :label="t('CRM_AI_TEAM.VOICE.STOP')"
          icon="i-lucide-volume-x"
          variant="faded"
          color="slate"
          size="xs"
          type="button"
          data-testid="ai-voice-stop"
          @click="dropVoice"
        />
        <Button
          v-if="lastReply && state === 'idle'"
          :label="t('CRM_AI_TEAM.VOICE.REPLAY')"
          icon="i-lucide-volume-2"
          variant="faded"
          color="slate"
          size="xs"
          type="button"
          data-testid="ai-voice-replay"
          @click="readAloud(lastReply)"
        />
      </div>
      <label class="flex flex-col w-full max-w-md min-w-0 gap-1 text-start">
        <span class="text-xs text-n-slate-11">
          {{ t('CRM_AI_TEAM.VOICE.ANSWER_VOICE') }}
        </span>
        <select
          v-model="voiceId"
          class="w-full min-w-0 !mb-0 text-sm"
          data-testid="ai-voice-select"
        >
          <option value="">{{ t('CRM_AI_TEAM.VOICE.BROWSER') }}</option>
          <option
            v-for="voice in voices"
            :key="voice.agent_id"
            :value="String(voice.agent_id)"
          >
            {{ voiceLabel(voice) }}
          </option>
        </select>
      </label>
      <p
        v-if="paidVoice"
        class="w-full m-0 text-xs break-words text-n-slate-11 [overflow-wrap:anywhere]"
        data-testid="ai-voice-paid-note"
      >
        {{ voiceLabel(paidVoice) }}
      </p>
      <p class="m-0 text-xs break-words text-n-slate-11">{{ costText }}</p>
    </template>
  </div>
</template>
