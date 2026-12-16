import { computed, reactive } from 'vue';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';

// Received WhatsApp Cloud API calls, answered in the agent's browser.
//
// Meta sends a WebRTC offer (ICE-lite, public candidate). The browser answers it
// directly, so the server only relays SDP and no TURN/STUN server is needed:
//   offer -> getUserMedia -> answer -> pre_accept -> media connected -> accept
// The microphone only starts sending after `accept` succeeds, as Meta asks.

export const WHATSAPP_VOICE_CALL_EVENTS = {
  RINGING: 'whatsapp_voice_call.ringing',
  UPDATED: 'whatsapp_voice_call.updated',
};

export const LIVE_STATUSES = ['ringing', 'accepting', 'in_progress'];
const ICE_GATHERING_TIMEOUT = 3000;
const MEDIA_CONNECT_TIMEOUT = 10000;
const RINGTONE_URL = '/audio/dashboard/ringtone.mp3';

const state = reactive({
  incoming: [],
  active: null,
  now: Date.now(),
  error: '',
});

let peer = null;
let localStream = null;
let remoteAudio = null;
let ringtone = null;
let clock = null;
let sessionId = 0;

const nowSeconds = () => Math.floor(state.now / 1000);

const isExpired = call =>
  call.ring_expires_at && call.ring_expires_at <= nowSeconds();

const ringingCalls = computed(() =>
  state.incoming.filter(call => call.status === 'ringing' && !isExpired(call))
);

const elapsedSeconds = computed(() => {
  const startedAt = state.active?.startedAt;
  if (!startedAt) return 0;
  return Math.max(0, Math.floor((state.now - startedAt) / 1000));
});

export const formatCallDuration = totalSeconds => {
  const seconds = Math.max(0, Math.floor(totalSeconds || 0));
  const hours = Math.floor(seconds / 3600);
  const minutes = Math.floor((seconds % 3600) / 60);
  const secs = String(seconds % 60).padStart(2, '0');
  if (hours > 0) return `${hours}:${String(minutes).padStart(2, '0')}:${secs}`;
  return `${minutes}:${secs}`;
};

const stopRingtone = () => {
  if (!ringtone) return;
  ringtone.pause();
  ringtone.currentTime = 0;
};

const syncRingtone = () => {
  const shouldRing = ringingCalls.value.length > 0 && !state.active;
  if (!shouldRing) {
    stopRingtone();
    return;
  }
  if (typeof Audio === 'undefined') return;
  if (!ringtone) {
    ringtone = new Audio(RINGTONE_URL);
    ringtone.loop = true;
  }
  if (ringtone.paused) {
    // Browsers block autoplay until the agent interacts with the page; the popup still shows.
    ringtone.play()?.catch?.(() => {});
  }
};

const stopClock = () => {
  if (!clock) return;
  clearInterval(clock);
  clock = null;
};

const tick = () => {
  state.now = Date.now();
  state.incoming = state.incoming.filter(call => !isExpired(call));
  syncRingtone();
  if (!state.incoming.length && !state.active) stopClock();
};

const startClock = () => {
  state.now = Date.now();
  if (clock) return;
  clock = setInterval(tick, 1000);
};

const upsertIncoming = call => {
  const others = state.incoming.filter(item => item.id !== call.id);
  state.incoming = call.status === 'ringing' ? [...others, call] : others;
  startClock();
  syncRingtone();
};

const releaseMedia = () => {
  if (peer) {
    peer.ontrack = null;
    peer.close();
  }
  localStream?.getTracks().forEach(track => track.stop());
  if (remoteAudio) {
    remoteAudio.pause?.();
    remoteAudio.srcObject = null;
  }
  peer = null;
  localStream = null;
  remoteAudio = null;
};

const finishActive = () => {
  sessionId += 1;
  releaseMedia();
  state.active = null;
  syncRingtone();
};

const setMicrophone = enabled => {
  localStream?.getAudioTracks().forEach(track => {
    track.enabled = enabled;
  });
};

const waitForIceGathering = pc =>
  new Promise(resolve => {
    if (pc.iceGatheringState === 'complete') {
      resolve();
      return;
    }
    const timer = setTimeout(resolve, ICE_GATHERING_TIMEOUT);
    pc.addEventListener('icegatheringstatechange', () => {
      if (pc.iceGatheringState !== 'complete') return;
      clearTimeout(timer);
      resolve();
    });
  });

// Resolves when media flows, or after the timeout: Meta may only start media after accept.
const waitForMedia = pc =>
  new Promise((resolve, reject) => {
    const isUp = () =>
      ['connected', 'completed'].includes(pc.iceConnectionState) ||
      pc.connectionState === 'connected';
    if (isUp()) {
      resolve();
      return;
    }
    const timer = setTimeout(resolve, MEDIA_CONNECT_TIMEOUT);
    const onChange = () => {
      if (isUp()) {
        clearTimeout(timer);
        resolve();
      } else if (pc.connectionState === 'failed') {
        clearTimeout(timer);
        reject(new Error('media_failed'));
      }
    };
    pc.addEventListener('iceconnectionstatechange', onChange);
    pc.addEventListener('connectionstatechange', onChange);
  });

const buildAnswer = async sdpOffer => {
  peer = new RTCPeerConnection({ iceServers: [] });
  remoteAudio = typeof Audio === 'undefined' ? null : new Audio();
  if (remoteAudio) remoteAudio.autoplay = true;
  peer.ontrack = event => {
    if (!remoteAudio) return;
    [remoteAudio.srcObject] = event.streams;
    remoteAudio.play?.()?.catch?.(() => {});
  };

  await peer.setRemoteDescription({ type: 'offer', sdp: sdpOffer });
  localStream = await navigator.mediaDevices.getUserMedia({ audio: true });
  localStream.getTracks().forEach(track => peer.addTrack(track, localStream));
  setMicrophone(false);

  const answer = await peer.createAnswer();
  await peer.setLocalDescription(answer);
  await waitForIceGathering(peer);
  return peer.localDescription.sdp;
};

const errorCode = error => {
  if (error?.name === 'NotAllowedError') return 'MIC_BLOCKED';
  if (error?.name === 'NotFoundError') return 'MIC_MISSING';
  if (error?.response?.status === 409) return 'TAKEN';
  return 'FAILED';
};

const answer = async call => {
  if (state.active) return false;
  sessionId += 1;
  const session = sessionId;
  // The agent may hang up or the customer may give up while we are still connecting.
  const ensureCurrent = () => {
    if (session !== sessionId) throw new Error('cancelled');
  };

  state.error = '';
  state.active = { call, phase: 'connecting', muted: false, startedAt: null };
  state.incoming = state.incoming.filter(item => item.id !== call.id);
  syncRingtone();

  let claimed = false;
  try {
    const { data } = await WhatsappVoiceCallsAPI.show(call.id);
    ensureCurrent();
    if (!data.sdp_offer) {
      throw Object.assign(new Error('gone'), { response: { status: 409 } });
    }

    const sdpAnswer = await buildAnswer(data.sdp_offer);
    ensureCurrent();
    await WhatsappVoiceCallsAPI.preAccept(call.id, sdpAnswer);
    claimed = true;
    ensureCurrent();
    await waitForMedia(peer);
    ensureCurrent();
    const { data: accepted } = await WhatsappVoiceCallsAPI.accept(call.id);
    ensureCurrent();

    setMicrophone(true);
    state.active = {
      call: accepted,
      phase: 'in_call',
      muted: false,
      startedAt: Date.now(),
    };
    startClock();
    return true;
  } catch (error) {
    const cancelled = error?.message === 'cancelled';
    if (!cancelled) state.error = errorCode(error);
    // A pre-accepted call must be closed at Meta, otherwise the customer keeps waiting.
    if (claimed) await WhatsappVoiceCallsAPI.terminate(call.id).catch(() => {});
    if (!cancelled || !state.active) finishActive();
    return false;
  }
};

const reject = async call => {
  state.incoming = state.incoming.filter(item => item.id !== call.id);
  syncRingtone();
  try {
    await WhatsappVoiceCallsAPI.reject(call.id);
  } catch (error) {
    state.error = errorCode(error);
  }
};

const hangUp = async () => {
  const callId = state.active?.call?.id;
  if (!callId) return;
  finishActive();
  await WhatsappVoiceCallsAPI.terminate(callId).catch(() => {});
};

const toggleMute = () => {
  if (state.active?.phase !== 'in_call') return;
  state.active.muted = !state.active.muted;
  setMicrophone(!state.active.muted);
};

// ActionCable: a call starts ringing for the agents of the inbox.
const onRinging = (call, { canRing = true } = {}) => {
  if (!canRing || call?.status !== 'ringing') return;
  upsertIncoming(call);
};

// ActionCable: someone answered/rejected, the customer hung up, or the call ended.
const onUpdated = call => {
  if (!call?.id) return;
  if (state.incoming.some(item => item.id === call.id)) upsertIncoming(call);

  const active = state.active?.call;
  if (!active || active.id !== call.id) return;
  if (LIVE_STATUSES.includes(call.status)) {
    state.active = { ...state.active, call: { ...active, ...call } };
  } else {
    finishActive();
  }
};

// After a page reload, ask for calls that are still ringing.
const restoreRinging = async ({ canRing = true } = {}) => {
  if (!canRing) return;
  try {
    const { data } = await WhatsappVoiceCallsAPI.ringing();
    (data?.payload || []).forEach(call => onRinging(call));
  } catch {
    // Nothing to restore; new calls still arrive through ActionCable.
  }
};

const clearError = () => {
  state.error = '';
};

// Test helper: back to a clean state between specs.
export const resetWhatsappVoiceCallState = () => {
  releaseMedia();
  stopRingtone();
  stopClock();
  ringtone = null;
  state.incoming = [];
  state.active = null;
  state.error = '';
  state.now = Date.now();
};

export function useWhatsappVoiceCall() {
  return {
    state,
    ringingCalls,
    elapsedSeconds,
    answer,
    reject,
    hangUp,
    toggleMute,
    onRinging,
    onUpdated,
    restoreRinging,
    clearError,
  };
}
