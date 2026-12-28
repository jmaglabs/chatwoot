<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  useId,
  useSlots,
} from 'vue';
import { useI18n } from 'vue-i18n';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import { useCallRecordingDownload } from 'dashboard/composables/useCallRecordingDownload';
import { usePolicy } from 'dashboard/composables/usePolicy';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// Recording and transcript of a call: in its card in the conversation (CallCard,
// which fills the slots) and in the "Ligações" page. Both come from Chatwoot with the agent's session; the
// link of Meta or Twilio never gets here. The transcript is what was said on the
// phone, so it is untrusted: always plain text.
const props = defineProps({
  callId: { type: [Number, String], required: true },
  // Number of the call in the account ("Ligação #12"). callId repeats between channels.
  number: { type: Number, default: null },
  // When the call was made, in seconds: the day goes in the name of the downloaded file.
  createdAt: { type: Number, default: null },
  // pending (being prepared), ready, failed, missing (Meta sent nothing), or empty (not asked for).
  recording: { type: String, default: '' },
  transcript: { type: String, default: '' },
  source: { type: String, default: 'whatsapp' }, // or 'twilio'
  // A transferred phone call has one recording per agent.
  parts: { type: Number, default: 1 },
  // What the person already asked for: 'recording' plays, 'transcript' shows the text.
  open: { type: String, default: '' },
});

const SOURCES = {
  whatsapp: WhatsappVoiceCallsAPI,
  twilio: TwilioVoiceCallsAPI,
};

const { t } = useI18n();
const { can } = usePolicy();
const { canDownload, isDownloading, downloadRecording } =
  useCallRecordingDownload();
// Without the permission, nothing about them: neither the buttons nor why one is missing.
const states = computed(() =>
  can('call_recording')
    ? { recording: props.recording, transcript: props.transcript }
    : {}
);
const id = useId();
const panelId = kind => `call-${kind}-${id}`;

const audioRefs = ref([]);
const audioUrls = ref([]);
const isAudioOpen = ref(false);
const isLoadingAudio = ref(false);
const audioFailed = ref(false);
// The file came, but this browser cannot play it (Safari and Ogg Opus).
const cannotPlay = ref(false);

const segments = ref(null);
const isLoadingText = ref(false);
const textFailed = ref(false);
const isTextOpen = ref(false);

const PENDING = { icon: 'i-lucide-clock', color: 'text-n-amber-11' };
const FAILED = { icon: 'i-lucide-triangle-alert', color: 'text-n-ruby-11' };
const MISSING = { icon: 'i-lucide-info', color: 'text-n-slate-11' };
const NOTICES = { pending: PENDING, failed: FAILED, missing: MISSING };

const noticeOf = (kind, state) => ({
  kind,
  ...NOTICES[state],
  text: t(
    `WHATSAPP_VOICE_CALL.CAPTURES.${kind.toUpperCase()}_${state.toUpperCase()}`
  ),
});
const notices = computed(() => {
  // Both missing for the same reason: one sentence is enough.
  const { recording, transcript } = states.value;
  if (recording === 'missing' && transcript === 'missing') {
    return [noticeOf('both', 'missing')];
  }
  return Object.entries(states.value)
    .filter(([, state]) => state in NOTICES)
    .map(([kind, state]) => noticeOf(kind, state));
});
const isAudioReady = computed(() => states.value.recording === 'ready');
const isTextReady = computed(() => states.value.transcript === 'ready');
const hasAudio = computed(() => audioUrls.value.length > 0);
const canSeek = computed(() => isAudioReady.value && !cannotPlay.value);

const loadAudio = async () => {
  if (hasAudio.value || isLoadingAudio.value) return;
  isLoadingAudio.value = true;
  audioFailed.value = false;
  try {
    const files = await Promise.all(
      Array.from({ length: props.parts }, (_, part) =>
        SOURCES[props.source].recording(props.callId, part)
      )
    );
    audioUrls.value = files.map(({ data }) => URL.createObjectURL(data));
  } catch {
    audioFailed.value = true;
  } finally {
    isLoadingAudio.value = false;
  }
};

const playFrom = async start => {
  await loadAudio();
  isAudioOpen.value = hasAudio.value;
  await nextTick();
  const [audio] = audioRefs.value;
  if (!audio) return;
  const play = () => {
    audio.currentTime = start;
    audio.play()?.catch(() => {});
  };
  if (audio.readyState > 0) play();
  else audio.addEventListener('loadedmetadata', play, { once: true });
};

const toggleAudio = () => {
  if (!isAudioOpen.value) {
    playFrom(0);
    return;
  }
  audioRefs.value.forEach(audio => audio.pause());
  isAudioOpen.value = false;
};

const toggleText = async () => {
  if (isTextOpen.value) {
    isTextOpen.value = false;
    return;
  }
  if (!segments.value) {
    isLoadingText.value = true;
    textFailed.value = false;
    try {
      const { data } = await WhatsappVoiceCallsAPI.transcript(props.callId);
      segments.value = data.segments || [];
    } catch {
      textFailed.value = true;
    } finally {
      isLoadingText.value = false;
    }
  }
  isTextOpen.value = !textFailed.value;
};

const clock = seconds => {
  const total = Math.floor(seconds || 0);
  const rest = String(total % 60).padStart(2, '0');
  return `${Math.floor(total / 60)}:${rest}`;
};
const speakerName = speaker =>
  speaker
    ? t(`WHATSAPP_VOICE_CALL.CAPTURES.SPEAKER.${speaker.toUpperCase()}`)
    : '';

// With a title, the card is already wide enough for most calls: what opens under it must
// not move the buttons the person has just clicked.
const slots = useSlots();
const width = computed(() => {
  if (!isAudioOpen.value && !isTextOpen.value) return 'w-fit';
  return slots.title ? 'w-fit min-w-[min(100%,28rem)]' : 'w-full';
});

// "Gravação da ligação #12": every text says which call it is about.
const textOf = (key, params) =>
  t(`WHATSAPP_VOICE_CALL.CAPTURES.${key}`, {
    call: props.number
      ? t('WHATSAPP_VOICE_CALL.CAPTURES.NUMBERED_CALL', {
          number: props.number,
        })
      : t('WHATSAPP_VOICE_CALL.CAPTURES.THIS_CALL'),
    ...params,
  });
const audioLabel = index =>
  props.parts > 1
    ? textOf('RECORDING_PART', { part: index + 1, total: props.parts })
    : textOf('RECORDING');

const actions = computed(() =>
  [
    isAudioReady.value && {
      kind: 'recording',
      icon: 'i-lucide-play',
      isOpen: isAudioOpen.value,
      isLoading: isLoadingAudio.value,
      toggle: toggleAudio,
    },
    isTextReady.value && {
      kind: 'transcript',
      icon: 'i-lucide-file-text',
      isOpen: isTextOpen.value,
      isLoading: isLoadingText.value,
      toggle: toggleText,
    },
  ]
    .filter(Boolean)
    .map(action => {
      const name = action.kind.toUpperCase();
      return {
        ...action,
        label: t(`WHATSAPP_VOICE_CALL.CAPTURES.${name}_SHORT`),
        name: textOf(`${action.isOpen ? 'CLOSE' : 'OPEN'}_${name}`),
      };
    })
);

// In the "Ligações" list (`open`) the button is already in the row of the call.
const hasDownload = computed(
  () => isAudioReady.value && canDownload.value && !props.open
);
// The browser has its own way to save an audio: here, only administrators have one.
const onAudioMenu = event => {
  if (!canDownload.value) event.preventDefault();
};

onMounted(() => {
  if (props.open === 'recording') toggleAudio();
  if (props.open === 'transcript') toggleText();
});
onBeforeUnmount(() => audioUrls.value.forEach(url => URL.revokeObjectURL(url)));
</script>

<template>
  <div
    class="flex flex-col gap-1 px-3 py-1.5 text-sm rounded-xl bg-n-alpha-1 text-n-slate-11"
    :class="width"
    data-test-id="call-captures"
  >
    <div v-if="$slots.title || actions.length" class="flex items-start gap-1.5">
      <slot name="icon" />
      <!-- One flow: the buttons come after the text, in the line where it ends. -->
      <div class="min-w-0 leading-5 [overflow-wrap:anywhere]">
        <span v-if="$slots.title" :class="{ 'me-4': actions.length }">
          <slot name="title" />
        </span>
        <div
          v-if="actions.length"
          class="inline-flex items-center h-5 gap-4 align-top"
        >
          <!-- Small to look at; the area that takes the touch is 40px high. -->
          <Button
            v-for="action in actions"
            :key="action.kind"
            v-tooltip.top="action.name"
            type="button"
            link
            xs
            :color="action.isOpen ? 'blue' : 'slate'"
            :icon="action.icon"
            :label="action.label"
            :is-loading="action.isLoading"
            :aria-label="action.name"
            :aria-expanded="action.isOpen"
            :aria-controls="panelId(action.kind)"
            class="relative h-5 !gap-1 before:absolute before:-inset-x-2 before:-inset-y-2.5 before:content-['']"
            :data-test-id="`call-${action.kind}-toggle`"
            @click="action.toggle"
          />
        </div>
      </div>
    </div>

    <p
      v-for="notice in notices"
      :key="notice.kind"
      class="flex items-start gap-1.5 m-0 text-xs"
      :class="notice.color"
      :data-test-id="`call-${notice.kind}-notice`"
    >
      <Icon
        :icon="notice.icon"
        class="flex-shrink-0 mt-px size-3.5"
        aria-hidden="true"
      />
      <span class="min-w-0 break-words">{{ notice.text }}</span>
    </p>

    <div
      v-show="isAudioOpen"
      :id="panelId('recording')"
      class="flex flex-col w-0 min-w-full gap-1.5"
      data-test-id="call-recording"
    >
      <div
        v-for="(url, index) in audioUrls"
        v-show="!cannotPlay"
        :key="url"
        class="flex flex-col gap-1"
      >
        <span class="text-xs" aria-hidden="true">{{ audioLabel(index) }}</span>
        <audio
          ref="audioRefs"
          :src="url"
          :aria-label="audioLabel(index)"
          controls
          controlslist="nodownload"
          class="w-full h-9"
          data-test-id="call-recording-audio"
          @error="cannotPlay = true"
          @contextmenu="onAudioMenu"
        />
      </div>
      <p v-if="cannotPlay" class="m-0" role="alert">
        {{ t('WHATSAPP_VOICE_CALL.CAPTURES.CANNOT_PLAY') }}
      </p>
      <Button
        v-if="hasDownload"
        type="button"
        xs
        faded
        slate
        icon="i-lucide-download"
        class="self-start"
        :label="t('WHATSAPP_VOICE_CALL.CAPTURES.DOWNLOAD')"
        :aria-label="textOf('DOWNLOAD_NAMED')"
        :is-loading="isDownloading"
        data-test-id="call-recording-download"
        @click="downloadRecording({ callId, number, createdAt, source, parts })"
      />
    </div>

    <p
      v-if="audioFailed"
      class="m-0 text-n-ruby-11"
      role="alert"
      data-test-id="call-recording-error"
    >
      {{ t('WHATSAPP_VOICE_CALL.CAPTURES.RECORDING_ERROR') }}
    </p>
    <p
      v-if="textFailed"
      class="m-0 text-n-ruby-11"
      role="alert"
      data-test-id="call-transcript-error"
    >
      {{ t('WHATSAPP_VOICE_CALL.CAPTURES.TRANSCRIPT_ERROR') }}
    </p>

    <div
      v-show="isTextOpen"
      :id="panelId('transcript')"
      class="flex flex-col w-0 min-w-full gap-1 overflow-y-auto max-h-80"
      data-test-id="call-transcript"
    >
      <span class="text-xs">{{ textOf('TRANSCRIPT') }}</span>
      <p v-if="segments && !segments.length" class="m-0">
        {{ t('WHATSAPP_VOICE_CALL.CAPTURES.TRANSCRIPT_EMPTY') }}
      </p>
      <ol v-else class="flex flex-col gap-1 p-0 m-0 list-none">
        <li v-for="(segment, index) in segments" :key="index">
          <component
            :is="canSeek ? 'button' : 'div'"
            :type="canSeek ? 'button' : undefined"
            class="flex items-start w-full gap-2 px-1 py-1 text-start rounded outline-none"
            :class="{
              'hover:bg-n-alpha-2 focus-visible:ring-2 focus-visible:ring-n-brand':
                canSeek,
            }"
            data-test-id="call-transcript-line"
            @click="canSeek && playFrom(segment.start)"
          >
            <span class="flex-shrink-0 tabular-nums text-n-slate-11">
              {{ clock(segment.start) }}
            </span>
            <span class="min-w-0 break-words text-n-slate-12">
              <span v-if="segment.speaker" class="font-medium">
                {{ `${speakerName(segment.speaker)}:` }}
              </span>
              {{ segment.text }}
            </span>
          </component>
        </li>
      </ol>
    </div>
  </div>
</template>
