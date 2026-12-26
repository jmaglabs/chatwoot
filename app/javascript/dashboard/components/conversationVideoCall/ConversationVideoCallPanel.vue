<script setup>
import { computed, onBeforeUnmount, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useWindowSize } from '@vueuse/core';
import { useAlert } from 'dashboard/composables';
import { copyTextToClipboard } from 'shared/helpers/clipboard';
import { frontendURL, conversationUrl } from 'dashboard/helper/URLHelper';
import NextButton from 'dashboard/components-next/button/Button.vue';
import {
  useConversationVideoCall,
  PEER_STATES,
} from 'dashboard/composables/useConversationVideoCall';

// Floating video call panel over the conversation: the agent keeps reading and replying
// in the chat while talking. Draggable and resizable on desktop, a top sheet on phones,
// and it can shrink to a small bar (the audio keeps playing).
const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { width: windowWidth } = useWindowSize();
const {
  state,
  localStream,
  remoteStream,
  hangUp,
  leave,
  sendLink,
  toggleAudio,
  toggleVideo,
  toggleMinimized,
} = useConversationVideoCall();

const remoteVideo = ref(null);
const localVideo = ref(null);
const position = ref(null);
const now = ref(Date.now());
const sending = ref(false);
let clock = null;
let drag = null;

const isPhone = computed(() => windowWidth.value < 640);
const ended = computed(() => state.peerState === PEER_STATES.ENDED);
const connected = computed(() => state.peerState === PEER_STATES.CONNECTED);

const statusText = computed(() => {
  if (state.error) {
    return t(`CONVERSATION_VIDEO_CALL.PANEL.ERRORS.${state.error}`);
  }
  const key = {
    [PEER_STATES.IDLE]: 'STARTING',
    [PEER_STATES.WAITING]: 'WAITING',
    [PEER_STATES.CONNECTING]: 'CONNECTING',
    [PEER_STATES.CONNECTED]: 'CONNECTED',
    [PEER_STATES.RECONNECTING]: 'RECONNECTING',
    [PEER_STATES.FAILED]: 'FAILED',
    [PEER_STATES.ENDED]: 'ENDED',
  }[state.peerState];
  return t(`CONVERSATION_VIDEO_CALL.PANEL.STATUS.${key}`, {
    name: state.contactName,
  });
});

const timer = computed(() => {
  if (!state.connectedAt) return '';
  const seconds = Math.max(
    0,
    Math.floor((now.value - state.connectedAt) / 1000)
  );
  const minutes = Math.floor(seconds / 60);
  return `${minutes}:${String(seconds % 60).padStart(2, '0')}`;
});

const showRemoteVideo = computed(
  () => connected.value && remoteStream.value && state.remoteMedia.video
);

const linkNotSent = computed(
  () => !!state.call?.link && !state.call?.link_sent
);

const inOtherPage = computed(
  () => String(route.params.conversation_id) !== String(state.conversationId)
);

const panelStyle = computed(() => {
  if (isPhone.value || !position.value) return {};
  return {
    left: `${position.value.x}px`,
    top: `${position.value.y}px`,
    right: 'auto',
  };
});

const attach = (element, stream) => {
  if (!element) return;
  if (element.srcObject !== stream) element.srcObject = stream || null;
  if (stream) element.play?.().catch(() => {});
};

watch([remoteVideo, remoteStream], () => {
  attach(remoteVideo.value, remoteStream.value);
});
watch([localVideo, localStream], () => {
  attach(localVideo.value, localStream.value);
});

watch(
  () => state.active,
  active => {
    clearInterval(clock);
    clock = null;
    if (active) {
      clock = setInterval(() => {
        now.value = Date.now();
      }, 1000);
    } else {
      position.value = null;
    }
  },
  { immediate: true }
);

function onDrag(event) {
  if (!drag) return;
  const maxX = window.innerWidth - drag.width;
  const maxY = window.innerHeight - 48;
  position.value = {
    x: Math.min(Math.max(0, event.clientX - drag.offsetX), Math.max(0, maxX)),
    y: Math.min(Math.max(0, event.clientY - drag.offsetY), Math.max(0, maxY)),
  };
}

function stopDrag() {
  drag = null;
  window.removeEventListener('pointermove', onDrag);
  window.removeEventListener('pointerup', stopDrag);
}

const startDrag = event => {
  if (isPhone.value || event.target.closest('button')) return;
  const panel = event.currentTarget.closest('[data-video-call-panel]');
  const rect = panel.getBoundingClientRect();
  drag = {
    offsetX: event.clientX - rect.left,
    offsetY: event.clientY - rect.top,
    width: rect.width,
  };
  window.addEventListener('pointermove', onDrag);
  window.addEventListener('pointerup', stopDrag);
};

onBeforeUnmount(() => {
  clearInterval(clock);
  stopDrag();
});

const copyLink = async () => {
  if (!state.call?.link) return;
  await copyTextToClipboard(state.call.link);
  useAlert(t('CONVERSATION_VIDEO_CALL.PANEL.LINK_COPIED'));
};

const resendLink = async () => {
  sending.value = true;
  try {
    const sent = await sendLink();
    useAlert(
      sent
        ? t('CONVERSATION_VIDEO_CALL.PANEL.LINK_SENT')
        : t('CONVERSATION_VIDEO_CALL.PANEL.LINK_NOT_SENT')
    );
  } catch (error) {
    useAlert(
      error?.response?.data?.reason === 'pending'
        ? t('CONVERSATION_VIDEO_CALL.CONFIRM.MUST_TAKE')
        : t('CONVERSATION_VIDEO_CALL.PANEL.ERRORS.START')
    );
  } finally {
    sending.value = false;
  }
};

const goToConversation = () => {
  router.push(
    frontendURL(
      conversationUrl({ accountId: state.accountId, id: state.conversationId })
    )
  );
};
</script>

<template>
  <div
    v-if="state.active"
    v-show="!state.minimized"
    data-video-call-panel
    data-test-id="conversation-video-call-panel"
    class="fixed z-[60] flex flex-col overflow-hidden border shadow-xl rounded-xl border-n-weak bg-n-solid-2"
    :class="
      isPhone
        ? 'inset-x-2 top-2 h-[min(28rem,55vh)]'
        : 'top-16 ltr:right-6 rtl:left-6 w-[26rem] h-[22rem] min-w-[18rem] min-h-[15rem] max-w-[90vw] max-h-[85vh] resize'
    "
    :style="panelStyle"
  >
    <div
      class="flex items-center gap-2 px-3 py-2 border-b border-n-weak select-none"
      :class="{ 'cursor-move': !isPhone }"
      @pointerdown="startDrag"
    >
      <span class="i-ph-video-camera size-4 text-n-blue-11 shrink-0" />
      <div class="flex-1 min-w-0">
        <p class="mb-0 text-sm font-medium break-words text-n-slate-12">
          {{ t('CONVERSATION_VIDEO_CALL.PANEL.TITLE') }}
          <span class="font-normal text-n-slate-11">
            {{
              t('CONVERSATION_VIDEO_CALL.PANEL.WITH', {
                name: state.contactName,
              })
            }}
          </span>
        </p>
      </div>
      <span v-if="timer" class="text-xs tabular-nums text-n-slate-11">
        {{ timer }}
      </span>
      <NextButton
        v-if="inOtherPage"
        v-tooltip.bottom="t('CONVERSATION_VIDEO_CALL.PANEL.GO_TO_CONVERSATION')"
        icon="i-ph-chat-circle-text"
        color="slate"
        size="xs"
        variant="ghost"
        :aria-label="t('CONVERSATION_VIDEO_CALL.PANEL.GO_TO_CONVERSATION')"
        @click="goToConversation"
      />
      <NextButton
        v-tooltip.bottom="t('CONVERSATION_VIDEO_CALL.PANEL.MINIMIZE')"
        icon="i-ph-arrows-in-simple"
        color="slate"
        size="xs"
        variant="ghost"
        :aria-label="t('CONVERSATION_VIDEO_CALL.PANEL.MINIMIZE')"
        data-test-id="conversation-video-call-minimize"
        @click="toggleMinimized"
      />
    </div>

    <div class="relative flex-1 min-h-0 bg-[#000]">
      <video
        v-show="showRemoteVideo"
        ref="remoteVideo"
        class="object-contain w-full h-full"
        autoplay
        playsinline
      />
      <div
        v-if="!showRemoteVideo"
        class="absolute inset-0 flex flex-col items-center justify-center gap-2 px-4 pt-4 pb-20 text-center sm:pb-24"
      >
        <span
          class="size-8"
          :class="
            connected
              ? 'i-ph-video-camera-slash text-white/70'
              : 'i-ph-video-camera text-white/70'
          "
        />
        <p
          class="mb-0 text-sm text-white"
          data-test-id="conversation-video-call-status"
        >
          {{
            connected && !state.remoteMedia.video
              ? t('CONVERSATION_VIDEO_CALL.PANEL.REMOTE_CAMERA_OFF')
              : statusText
          }}
        </p>
      </div>
      <p
        v-if="connected && !state.remoteMedia.audio"
        class="absolute px-2 py-1 mb-0 text-xs text-white rounded-md top-2 ltr:left-2 rtl:right-2 bg-[rgb(0_0_0/0.6)]"
      >
        {{ t('CONVERSATION_VIDEO_CALL.PANEL.REMOTE_MUTED') }}
      </p>
      <div
        v-if="localStream"
        class="absolute overflow-hidden border rounded-lg bottom-2 ltr:right-2 rtl:left-2 w-20 sm:w-28 aspect-[4/3] border-white/30 bg-n-slate-12"
      >
        <video
          v-show="state.video && state.hasVideo"
          ref="localVideo"
          class="object-cover w-full h-full -scale-x-100"
          autoplay
          playsinline
          muted
        />
        <span
          v-if="!state.video || !state.hasVideo"
          class="absolute inset-0 flex items-center justify-center text-xs text-white"
        >
          {{ t('CONVERSATION_VIDEO_CALL.PANEL.YOU') }}
        </span>
      </div>
    </div>

    <p
      v-if="linkNotSent && !ended"
      class="px-3 py-2 mb-0 text-xs border-t text-n-amber-11 border-n-weak"
      data-test-id="conversation-video-call-link-not-sent"
    >
      {{ t('CONVERSATION_VIDEO_CALL.PANEL.LINK_NOT_SENT') }}
    </p>

    <div
      class="flex flex-wrap items-center justify-center gap-2 px-3 py-2 border-t border-n-weak"
    >
      <template v-if="!ended">
        <NextButton
          v-tooltip.top="
            state.audio
              ? t('CONVERSATION_VIDEO_CALL.PANEL.MUTE')
              : t('CONVERSATION_VIDEO_CALL.PANEL.UNMUTE')
          "
          :icon="state.audio ? 'i-ph-microphone' : 'i-ph-microphone-slash'"
          :color="state.audio ? 'slate' : 'ruby'"
          size="sm"
          variant="faded"
          :disabled="!localStream"
          :aria-label="
            state.audio
              ? t('CONVERSATION_VIDEO_CALL.PANEL.MUTE')
              : t('CONVERSATION_VIDEO_CALL.PANEL.UNMUTE')
          "
          data-test-id="conversation-video-call-mic"
          @click="toggleAudio"
        />
        <NextButton
          v-tooltip.top="
            state.video
              ? t('CONVERSATION_VIDEO_CALL.PANEL.CAMERA_OFF')
              : t('CONVERSATION_VIDEO_CALL.PANEL.CAMERA_ON')
          "
          :icon="state.video ? 'i-ph-video-camera' : 'i-ph-video-camera-slash'"
          :color="state.video ? 'slate' : 'ruby'"
          size="sm"
          variant="faded"
          :disabled="!localStream || !state.hasVideo"
          :aria-label="
            state.video
              ? t('CONVERSATION_VIDEO_CALL.PANEL.CAMERA_OFF')
              : t('CONVERSATION_VIDEO_CALL.PANEL.CAMERA_ON')
          "
          data-test-id="conversation-video-call-camera"
          @click="toggleVideo"
        />
        <NextButton
          v-tooltip.top="t('CONVERSATION_VIDEO_CALL.PANEL.HANG_UP')"
          icon="i-ph-phone-x"
          color="ruby"
          size="sm"
          :aria-label="t('CONVERSATION_VIDEO_CALL.PANEL.HANG_UP')"
          data-test-id="conversation-video-call-hangup"
          @click="hangUp"
        />
        <NextButton
          v-tooltip.top="t('CONVERSATION_VIDEO_CALL.PANEL.COPY_LINK')"
          icon="i-ph-link"
          color="slate"
          size="sm"
          variant="faded"
          :disabled="!state.call?.link"
          :aria-label="t('CONVERSATION_VIDEO_CALL.PANEL.COPY_LINK')"
          data-test-id="conversation-video-call-copy"
          @click="copyLink"
        />
        <NextButton
          v-if="linkNotSent"
          v-tooltip.top="t('CONVERSATION_VIDEO_CALL.PANEL.SEND_LINK')"
          icon="i-ph-paper-plane-tilt"
          color="slate"
          size="sm"
          variant="faded"
          :is-loading="sending"
          :aria-label="t('CONVERSATION_VIDEO_CALL.PANEL.SEND_LINK')"
          @click="resendLink"
        />
      </template>
      <NextButton
        v-else
        :label="t('CONVERSATION_VIDEO_CALL.CONFIRM.CANCEL')"
        color="slate"
        size="sm"
        variant="faded"
        data-test-id="conversation-video-call-close"
        @click="leave"
      />
    </div>
  </div>

  <div
    v-if="state.active && state.minimized"
    data-test-id="conversation-video-call-minimized"
    class="flex items-center gap-2 py-1.5 ltr:pl-3 ltr:pr-1.5 rtl:pr-3 rtl:pl-1.5 border rounded-full shadow-lg border-n-weak bg-n-solid-2 max-w-[calc(100vw-2rem)]"
  >
    <span
      class="size-2 rounded-full shrink-0"
      :class="connected ? 'bg-n-teal-9' : 'bg-n-amber-9'"
    />
    <span class="min-w-0 text-sm break-words text-n-slate-12">
      {{ timer || statusText }}
    </span>
    <NextButton
      v-tooltip.top="t('CONVERSATION_VIDEO_CALL.PANEL.EXPAND')"
      icon="i-ph-arrows-out-simple"
      color="slate"
      size="xs"
      variant="ghost"
      :aria-label="t('CONVERSATION_VIDEO_CALL.PANEL.EXPAND')"
      data-test-id="conversation-video-call-expand"
      @click="toggleMinimized"
    />
    <NextButton
      v-if="!ended"
      v-tooltip.top="t('CONVERSATION_VIDEO_CALL.PANEL.HANG_UP')"
      icon="i-ph-phone-x"
      color="ruby"
      size="xs"
      :aria-label="t('CONVERSATION_VIDEO_CALL.PANEL.HANG_UP')"
      @click="hangUp"
    />
  </div>
</template>
