<script setup>
import {
  computed,
  onBeforeUnmount,
  onMounted,
  ref,
  shallowRef,
  watch,
} from 'vue';
import { useI18n } from 'vue-i18n';
import VideoCallPeer, {
  PEER_STATES,
  mediaErrorCode,
  openLocalMedia,
} from 'shared/helpers/VideoCallPeer';

// Contact side of a conversation video call: opened from the link sent in the chat,
// without login. The camera starts only after the tap on "Join" (iOS needs the gesture).
const props = defineProps({
  config: { type: Object, default: () => ({}) },
});

const { t } = useI18n();

const phase = ref(props.config.available ? 'intro' : 'unavailable');
const peerState = ref(PEER_STATES.IDLE);
const errorCode = ref(null);
const audio = ref(true);
const video = ref(true);
const hasVideo = ref(true);
const remoteMedia = ref({ audio: true, video: true });
const localStream = shallowRef(null);
const remoteStream = shallowRef(null);
const localVideo = ref(null);
const remoteVideo = ref(null);
let peer = null;

const userAgent = navigator.userAgent || '';
const isWebView = /Instagram|FBAN|FBAV|TikTok|musical_ly|Line\//i.test(
  userAgent
);
const isIOS = /iPhone|iPad|iPod/i.test(userAgent);

const brandName = computed(
  () =>
    window.globalConfig?.BRAND_NAME || window.globalConfig?.INSTALLATION_NAME
);
const logo = computed(() => window.globalConfig?.LOGO_THUMBNAIL);
const connected = computed(() => peerState.value === PEER_STATES.CONNECTED);
const showRemoteVideo = computed(
  () => connected.value && remoteStream.value && remoteMedia.value.video
);

const errorText = computed(() => {
  if (!errorCode.value) return '';
  if (errorCode.value === 'PERMISSION' && isIOS) {
    return t('VIDEO_CALL.ERRORS.PERMISSION_IOS');
  }
  return t(`VIDEO_CALL.ERRORS.${errorCode.value}`);
});

const statusText = computed(() => {
  if (phase.value === 'unavailable') return t('VIDEO_CALL.UNAVAILABLE');
  if (phase.value === 'left') return t('VIDEO_CALL.LEFT');
  if (phase.value === 'joining') return t('VIDEO_CALL.JOINING');
  if (connected.value && !remoteMedia.value.video) {
    return t('VIDEO_CALL.REMOTE_CAMERA_OFF');
  }
  return {
    [PEER_STATES.IDLE]: t('VIDEO_CALL.WAITING'),
    [PEER_STATES.WAITING]: t('VIDEO_CALL.WAITING'),
    [PEER_STATES.CONNECTING]: t('VIDEO_CALL.CONNECTING'),
    [PEER_STATES.CONNECTED]: t('VIDEO_CALL.CONNECTED'),
    [PEER_STATES.RECONNECTING]: t('VIDEO_CALL.RECONNECTING'),
    [PEER_STATES.FAILED]: t('VIDEO_CALL.FAILED'),
    [PEER_STATES.ENDED]: t('VIDEO_CALL.ENDED'),
  }[peerState.value];
});

const attach = (element, stream) => {
  if (!element) return;
  if (element.srcObject !== stream) element.srcObject = stream || null;
  if (stream) element.play?.().catch(() => {});
};

watch([localVideo, localStream], () =>
  attach(localVideo.value, localStream.value)
);
watch([remoteVideo, remoteStream], () =>
  attach(remoteVideo.value, remoteStream.value)
);

const join = async () => {
  if (isWebView) {
    errorCode.value = 'WEBVIEW';
    return;
  }
  errorCode.value = null;
  phase.value = 'joining';
  try {
    const stream = await openLocalMedia();
    localStream.value = stream;
    hasVideo.value = stream.getVideoTracks().length > 0;
    video.value = hasVideo.value;
    peer = new VideoCallPeer({
      role: 'guest',
      params: { token: props.config.token },
      iceServers: props.config.iceServers || [],
      onState: state => {
        peerState.value = state;
        if (state === PEER_STATES.ENDED) {
          localStream.value = null;
          remoteStream.value = null;
        }
      },
      onRemoteStream: stream_ => {
        remoteStream.value = stream_;
      },
      onRemoteMedia: media => {
        remoteMedia.value = { ...remoteMedia.value, ...media };
      },
    });
    peer.media = { audio: true, video: hasVideo.value };
    peer.start(stream);
    phase.value = 'call';
  } catch (error) {
    errorCode.value = mediaErrorCode(error);
    phase.value = 'intro';
  }
};

const toggle = kind => {
  if (!peer) return;
  const target = kind === 'audio' ? audio : video;
  target.value = !target.value;
  peer.setMedia(kind, target.value);
};

const leave = () => {
  peer?.stop();
  peer = null;
  localStream.value = null;
  remoteStream.value = null;
  phase.value = 'left';
};

onMounted(() => {
  if (window.matchMedia?.('(prefers-color-scheme: dark)').matches) {
    document.documentElement.classList.add('dark');
  }
});

onBeforeUnmount(() => peer?.stop());
</script>

<template>
  <div
    class="flex flex-col w-full h-full min-h-0 bg-n-background text-n-slate-12"
  >
    <header
      class="flex items-center gap-3 px-4 py-3 border-b border-n-weak shrink-0"
    >
      <img v-if="logo" :src="logo" alt="" class="rounded-md size-8" />
      <div class="min-w-0">
        <p class="m-0 text-sm font-semibold break-words">
          {{ t('VIDEO_CALL.TITLE') }}
          <span v-if="config.agentName" class="font-normal text-n-slate-11">
            {{ t('VIDEO_CALL.WITH_AGENT', { name: config.agentName }) }}
          </span>
        </p>
        <p v-if="brandName" class="m-0 text-xs break-words text-n-slate-11">
          {{ brandName }}
        </p>
      </div>
    </header>

    <main class="relative flex-1 min-h-0 bg-[#000]">
      <video
        v-show="showRemoteVideo"
        ref="remoteVideo"
        class="object-contain w-full h-full"
        autoplay
        playsinline
      />
      <div
        v-if="!showRemoteVideo"
        class="absolute inset-0 flex flex-col items-center justify-center gap-4 p-6 text-center"
      >
        <span
          v-if="phase !== 'unavailable'"
          class="i-ph-video-camera size-10 text-white/70"
        />
        <p
          class="max-w-sm m-0 text-base text-white"
          data-test-id="video-call-status"
        >
          {{ phase === 'intro' ? t('VIDEO_CALL.INTRO') : statusText }}
        </p>
        <p
          v-if="errorText"
          class="max-w-sm m-0 text-sm text-n-ruby-9"
          data-test-id="video-call-error"
        >
          {{ errorText }}
        </p>
        <button
          v-if="phase === 'intro'"
          type="button"
          class="px-5 py-3 text-base font-medium text-white rounded-full bg-n-blue-9 hover:opacity-90"
          data-test-id="video-call-join"
          @click="join"
        >
          {{ errorText ? t('VIDEO_CALL.TRY_AGAIN') : t('VIDEO_CALL.JOIN') }}
        </button>
      </div>
      <p
        v-if="connected && !remoteMedia.audio"
        class="absolute px-2 py-1 m-0 text-xs text-white rounded-md top-3 left-3 bg-[rgb(0_0_0/0.6)]"
      >
        {{ t('VIDEO_CALL.REMOTE_MUTED') }}
      </p>
      <div
        v-if="localStream"
        class="absolute overflow-hidden border rounded-xl bottom-3 right-3 w-28 sm:w-40 aspect-[3/4] sm:aspect-[4/3] border-white/30 bg-n-slate-12"
      >
        <video
          v-show="video && hasVideo"
          ref="localVideo"
          class="object-cover w-full h-full -scale-x-100"
          autoplay
          playsinline
          muted
        />
        <span
          v-if="!video || !hasVideo"
          class="absolute inset-0 flex items-center justify-center text-xs text-white"
        >
          {{ t('VIDEO_CALL.YOU') }}
        </span>
      </div>
    </main>

    <footer
      v-if="phase === 'call' && peerState !== 'ended'"
      class="flex items-center justify-center gap-4 px-4 pt-3 pb-[max(0.75rem,env(safe-area-inset-bottom))] border-t border-n-weak shrink-0"
    >
      <button
        type="button"
        class="flex items-center justify-center rounded-full size-12"
        :class="
          audio ? 'bg-n-alpha-2 text-n-slate-12' : 'bg-n-ruby-9 text-white'
        "
        :aria-label="audio ? t('VIDEO_CALL.MUTE') : t('VIDEO_CALL.UNMUTE')"
        :title="audio ? t('VIDEO_CALL.MUTE') : t('VIDEO_CALL.UNMUTE')"
        data-test-id="video-call-mic"
        @click="toggle('audio')"
      >
        <span
          class="size-6"
          :class="audio ? 'i-ph-microphone' : 'i-ph-microphone-slash'"
        />
      </button>
      <button
        type="button"
        class="flex items-center justify-center text-white rounded-full size-14 bg-n-ruby-9"
        :aria-label="t('VIDEO_CALL.LEAVE')"
        :title="t('VIDEO_CALL.LEAVE')"
        data-test-id="video-call-leave"
        @click="leave"
      >
        <span class="i-ph-phone-x size-7" />
      </button>
      <button
        type="button"
        class="flex items-center justify-center rounded-full size-12 disabled:opacity-40"
        :class="
          video ? 'bg-n-alpha-2 text-n-slate-12' : 'bg-n-ruby-9 text-white'
        "
        :disabled="!hasVideo"
        :aria-label="
          video ? t('VIDEO_CALL.CAMERA_OFF') : t('VIDEO_CALL.CAMERA_ON')
        "
        :title="video ? t('VIDEO_CALL.CAMERA_OFF') : t('VIDEO_CALL.CAMERA_ON')"
        data-test-id="video-call-camera"
        @click="toggle('video')"
      >
        <span
          class="size-6"
          :class="video ? 'i-ph-video-camera' : 'i-ph-video-camera-slash'"
        />
      </button>
    </footer>
  </div>
</template>

<style lang="scss">
@import 'tailwindcss/base';
@import 'tailwindcss/components';
@import 'tailwindcss/utilities';
@import 'shared/assets/fonts/widget_fonts';
@import 'dashboard/assets/scss/next-colors';

html,
body,
#app {
  height: 100%;
  margin: 0;
}

body {
  font-family:
    'Inter',
    -apple-system,
    system-ui,
    BlinkMacSystemFont,
    'Segoe UI',
    Roboto,
    'Helvetica Neue',
    Arial,
    sans-serif;
  -webkit-font-smoothing: antialiased;
}
</style>
