<script setup>
import {
  computed,
  nextTick,
  onBeforeUnmount,
  onMounted,
  ref,
  useId,
} from 'vue';
import { useI18n } from 'vue-i18n';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';

// Recording and transcript of a call: under its line in the conversation and in
// the "Ligações" page. Both come from Chatwoot with the agent's session; the
// link of Meta or Twilio never gets here. The transcript is what was said on the
// phone, so it is untrusted: always plain text.
const props = defineProps({
  callId: { type: [Number, String], required: true },
  // pending (being prepared), ready, failed, or empty (not asked for).
  recording: { type: String, default: '' },
  transcript: { type: String, default: '' },
  source: { type: String, default: 'whatsapp' }, // or 'twilio'
  // A transferred phone call has one recording per agent.
  parts: { type: Number, default: 1 },
  // What the person already asked for: 'recording' plays, 'transcript' shows the text.
  open: { type: String, default: '' },
});

const SOURCES = {
  whatsapp: { api: WhatsappVoiceCallsAPI, extension: 'ogg' },
  twilio: { api: TwilioVoiceCallsAPI, extension: 'mp3' },
};

const { t } = useI18n();
const transcriptId = `call-transcript-${useId()}`;

const audioRefs = ref([]);
const audioUrls = ref([]);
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

const notices = computed(() =>
  ['recording', 'transcript']
    .filter(kind => ['pending', 'failed'].includes(props[kind]))
    .map(kind => ({
      kind,
      ...(props[kind] === 'failed' ? FAILED : PENDING),
      text: t(
        `WHATSAPP_VOICE_CALL.CAPTURES.${kind.toUpperCase()}_${props[kind].toUpperCase()}`
      ),
    }))
);
const isAudioReady = computed(() => props.recording === 'ready');
const isTextReady = computed(() => props.transcript === 'ready');
const hasAudio = computed(() => audioUrls.value.length > 0);
const canSeek = computed(() => isAudioReady.value && !cannotPlay.value);

const loadAudio = async () => {
  if (hasAudio.value || isLoadingAudio.value) return;
  isLoadingAudio.value = true;
  audioFailed.value = false;
  try {
    const { api } = SOURCES[props.source];
    const files = await Promise.all(
      Array.from({ length: props.parts }, (_, part) =>
        api.recording(props.callId, part)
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

const audioLabel = index =>
  props.parts > 1
    ? t('WHATSAPP_VOICE_CALL.CAPTURES.RECORDING_PART', {
        part: index + 1,
        total: props.parts,
      })
    : t('WHATSAPP_VOICE_CALL.CAPTURES.RECORDING');
const fileName = index => {
  const part = props.parts > 1 ? `-${index + 1}` : '';
  return `${t('WHATSAPP_VOICE_CALL.CAPTURES.FILE_NAME')}-${props.callId}${part}.${SOURCES[props.source].extension}`;
};

onMounted(() => {
  if (props.open === 'recording') playFrom(0);
  if (props.open === 'transcript') toggleText();
});
onBeforeUnmount(() => audioUrls.value.forEach(url => URL.revokeObjectURL(url)));
</script>

<template>
  <div
    class="flex flex-col w-full gap-2 p-3 text-sm rounded-lg bg-n-alpha-1 text-n-slate-11"
    data-test-id="call-captures"
  >
    <p
      v-for="notice in notices"
      :key="notice.kind"
      class="flex items-start gap-1.5 m-0"
      :class="notice.color"
      :data-test-id="`call-${notice.kind}-notice`"
    >
      <Icon
        :icon="notice.icon"
        class="flex-shrink-0 mt-0.5 size-4"
        aria-hidden="true"
      />
      <span class="min-w-0 break-words">{{ notice.text }}</span>
    </p>

    <template v-if="hasAudio">
      <div
        v-for="(url, index) in audioUrls"
        v-show="!cannotPlay"
        :key="url"
        class="flex flex-col gap-1"
      >
        <span v-if="parts > 1" class="text-xs" aria-hidden="true">
          {{ audioLabel(index) }}
        </span>
        <audio
          ref="audioRefs"
          :src="url"
          :aria-label="audioLabel(index)"
          controls
          class="w-full h-9"
          data-test-id="call-recording-audio"
          @error="cannotPlay = true"
        />
      </div>
      <p v-if="cannotPlay" class="m-0" role="alert">
        {{ t('WHATSAPP_VOICE_CALL.CAPTURES.CANNOT_PLAY') }}
        <a
          v-for="(url, index) in audioUrls"
          :key="url"
          :href="url"
          :download="fileName(index)"
          class="text-n-blue-11 hover:underline me-2"
          data-test-id="call-recording-download"
        >
          {{ t('WHATSAPP_VOICE_CALL.CAPTURES.DOWNLOAD') }}
        </a>
      </p>
    </template>

    <div
      v-if="isTextReady || (isAudioReady && !hasAudio)"
      class="flex flex-wrap items-center gap-2"
    >
      <Button
        v-if="isAudioReady && !hasAudio"
        type="button"
        xs
        faded
        slate
        icon="i-lucide-play"
        :label="t('WHATSAPP_VOICE_CALL.CAPTURES.PLAY')"
        :is-loading="isLoadingAudio"
        data-test-id="call-recording-play"
        @click="playFrom(0)"
      />
      <Button
        v-if="isTextReady"
        type="button"
        xs
        faded
        slate
        :icon="isTextOpen ? 'i-lucide-chevron-up' : 'i-lucide-chevron-down'"
        :label="
          t(
            `WHATSAPP_VOICE_CALL.CAPTURES.${isTextOpen ? 'HIDE_TRANSCRIPT' : 'SHOW_TRANSCRIPT'}`
          )
        "
        :is-loading="isLoadingText"
        :aria-expanded="isTextOpen"
        :aria-controls="transcriptId"
        data-test-id="call-transcript-toggle"
        @click="toggleText"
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
      :id="transcriptId"
      class="overflow-y-auto max-h-80"
      data-test-id="call-transcript"
    >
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
