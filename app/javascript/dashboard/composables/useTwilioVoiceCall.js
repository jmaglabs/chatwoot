import { computed, reactive, ref } from 'vue';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';

// "Ligação (Twilio)" calls in the agent's browser, with the Twilio Voice JS SDK.
// Each inbox has its own Twilio account, so every call gets a Device with that inbox's token.
//
// Made by the agent ("Ligar"):
//   microphone -> POST create (call + token) -> device.connect({ CallId })
//   -> Twilio dials the customer from the inbox number -> customer picks up
// Received:
//   ActionCable "ringing" -> Atender -> POST accept (first agent wins, 409 for the others)
//   -> device.connect({ CallId }) -> the agent joins the conference where the customer waits
// The server decides numbers, caller ID and permissions; the browser only sends the call id.

export const TWILIO_VOICE_CALL_EVENTS = {
  RINGING: 'twilio_voice_call.ringing',
  UPDATED: 'twilio_voice_call.updated',
};

export const TWILIO_LIVE_STATUSES = [
  'ringing',
  'accepting',
  'dialing',
  'in_progress',
];
// Inbox ring time is 10-60 s; a popup older than this is stale even if no update arrived.
const MAX_RING_SECONDS = 90;
const RINGTONE_URL = '/audio/dashboard/ringtone.mp3';
const DEVICE_OPTIONS = {
  codecPreferences: ['opus', 'pcmu'],
  closeProtection: true,
  logLevel: 'error',
};

const state = reactive({
  incoming: [],
  active: null,
  now: Date.now(),
  error: '',
});

let device = null;
let twilioCall = null;
let ringtone = null;
let clock = null;
let sessionId = 0;

const nowSeconds = () => Math.floor(state.now / 1000);

const isStale = call =>
  call.created_at && call.created_at + MAX_RING_SECONDS <= nowSeconds();

const ringingCalls = computed(() =>
  state.incoming.filter(call => call.status === 'ringing' && !isStale(call))
);

const elapsedSeconds = computed(() => {
  const startedAt = state.active?.startedAt;
  if (!startedAt) return 0;
  return Math.max(0, Math.floor((state.now - startedAt) / 1000));
});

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
  state.incoming = state.incoming.filter(call => !isStale(call));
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

const releaseDevice = () => {
  const call = twilioCall;
  const current = device;
  twilioCall = null;
  device = null;
  try {
    call?.disconnect();
  } catch {
    // Already closed.
  }
  try {
    current?.destroy();
  } catch {
    // Already destroyed.
  }
};

const finishActive = () => {
  sessionId += 1;
  releaseDevice();
  state.active = null;
  syncRingtone();
};

const setInCall = () => {
  if (!state.active || state.active.phase === 'in_call') return;
  state.active = { ...state.active, phase: 'in_call', startedAt: Date.now() };
  startClock();
};

const mergeActiveCall = call => {
  if (!state.active) return;
  state.active = { ...state.active, call: { ...state.active.call, ...call } };
};

// Asks for the microphone before anything is created at Twilio, so a blocked
// microphone never leaves a customer waiting. The SDK opens its own stream later.
const checkMicrophone = async () => {
  const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
  stream.getTracks().forEach(track => track.stop());
};

const errorCode = error => {
  if (error?.name === 'NotAllowedError') return 'MIC_BLOCKED';
  if (error?.name === 'NotFoundError') return 'MIC_MISSING';
  if (error?.response?.status === 409) return 'TAKEN';
  return 'FAILED';
};

// Reasons of the server (Outbound#blocked_reason) shown when "Ligar" fails.
const BLOCKED_DIAL_ERRORS = {
  not_inbox_member: 'NOT_MEMBER',
  not_twilio_voice: 'FAILED',
  unavailable: 'UNAVAILABLE',
  invalid_number: 'INVALID_NUMBER',
  own_number: 'OWN_NUMBER',
  contact_blocked: 'CONTACT_BLOCKED',
  account_paused: 'PAUSED',
  outside_hours: 'OUTSIDE_HOURS',
  call_in_progress: 'BUSY',
};

export const blockedReasonCode = reason => BLOCKED_DIAL_ERRORS[reason] || '';

const dialErrorCode = error =>
  blockedReasonCode(error?.response?.data?.error) || errorCode(error);

// Why an outbound call ended before the customer picked up.
const OUTBOUND_END_ERRORS = {
  missed: 'NO_ANSWER',
  rejected: 'DECLINED',
  failed: 'FAILED',
};

const createDevice = async (token, inboxId) => {
  const { Device } = await import('@twilio/voice-sdk');
  const created = new Device(token, DEVICE_OPTIONS);
  created.on('tokenWillExpire', async () => {
    try {
      const { data } = await TwilioVoiceCallsAPI.token(inboxId);
      created.updateToken(data.token);
    } catch {
      // The call keeps going; only a new call would need a fresh token.
    }
  });
  created.on('error', () => {});
  return created;
};

// The Twilio side of the call: picked up, hung up, or failed.
const bindCall = (call, session) => {
  const isCurrent = () => session === sessionId;
  // The agent may press "Mudo" while the call is still connecting.
  if (state.active?.muted) call.mute(true);
  call.on('accept', () => {
    // Outbound calls use answerOnBridge: "accept" only fires once the customer picks up.
    if (isCurrent()) setInCall();
  });
  const ended = () => {
    if (!isCurrent()) return;
    if (state.active?.outbound && state.active.phase !== 'in_call') {
      state.error =
        OUTBOUND_END_ERRORS[state.active.call?.status] || state.error;
    }
    finishActive();
  };
  call.on('disconnect', ended);
  call.on('cancel', ended);
  call.on('reject', ended);
  call.on('error', () => {
    if (!isCurrent()) return;
    state.error = 'FAILED';
    finishActive();
  });
};

const connect = async ({ token, inboxId, callId }, ensureCurrent) => {
  device = await createDevice(token, inboxId);
  ensureCurrent();
  twilioCall = await device.connect({ params: { CallId: String(callId) } });
  ensureCurrent();
  return twilioCall;
};

const newSession = () => {
  sessionId += 1;
  const session = sessionId;
  const ensureCurrent = () => {
    if (session !== sessionId) throw new Error('cancelled');
  };
  return { session, ensureCurrent };
};

// "Ligar": call the customer of a conversation (or a number) from a voice inbox.
// `contact` and `inboxName` only feed the screen while dialing.
const dial = async ({
  inboxId,
  conversationId = null,
  to = null,
  contact = null,
  inboxName = '',
}) => {
  if (state.active) return false;
  const { session, ensureCurrent } = newSession();

  state.error = '';
  state.active = {
    call: {
      inbox_id: inboxId,
      conversation_id: conversationId,
      contact,
      inbox_name: inboxName,
      to_number: to,
    },
    phase: 'dialing',
    outbound: true,
    muted: false,
    startedAt: null,
  };
  syncRingtone();

  let callId = null;
  try {
    await checkMicrophone();
    ensureCurrent();
    const { data } = await TwilioVoiceCallsAPI.dial({
      inboxId,
      conversationId,
      to,
    });
    callId = data.id;
    ensureCurrent();
    mergeActiveCall(data);
    const call = await connect({ ...data, inboxId, callId }, ensureCurrent);
    bindCall(call, session);
    return true;
  } catch (error) {
    const cancelled = error?.message === 'cancelled';
    if (!cancelled) {
      state.error = dialErrorCode(error);
      finishActive();
    }
    // A call created at the server must not stay "dialing" if the browser gave up.
    if (callId) await TwilioVoiceCallsAPI.hangup(callId).catch(() => {});
    return false;
  }
};

// "Atender": the first agent to accept joins the customer's conference.
const answer = async call => {
  if (state.active) return false;
  const { session, ensureCurrent } = newSession();

  state.error = '';
  state.active = {
    call,
    phase: 'connecting',
    outbound: false,
    muted: false,
    startedAt: null,
  };
  state.incoming = state.incoming.filter(item => item.id !== call.id);
  syncRingtone();

  try {
    await checkMicrophone();
    ensureCurrent();
    const { data } = await TwilioVoiceCallsAPI.accept(call.id);
    ensureCurrent();
    mergeActiveCall(data);
    const connected = await connect(
      { ...data, inboxId: data.inbox_id, callId: call.id },
      ensureCurrent
    );
    bindCall(connected, session);
    return true;
  } catch (error) {
    if (error?.message !== 'cancelled') {
      state.error = errorCode(error);
      finishActive();
    }
    // Not connected in time: the server gives the call back to the queue (ACCEPT_WINDOW).
    return false;
  }
};

// "Ignorar": hides the popup for this agent; the call keeps ringing for the others.
const dismiss = call => {
  state.incoming = state.incoming.filter(item => item.id !== call.id);
  syncRingtone();
};

const hangUp = async () => {
  if (!state.active) return;
  // While dialing, the call may not have an id yet: `dial` hangs it up when the server replies.
  const callId = state.active.call?.id;
  finishActive();
  if (!callId) return;
  await TwilioVoiceCallsAPI.hangup(callId).catch(() => {});
};

// Keys the customer's phone menu understands ("press 1 for sales").
export const DTMF_KEYS = [
  '1',
  '2',
  '3',
  '4',
  '5',
  '6',
  '7',
  '8',
  '9',
  '*',
  '0',
  '#',
];
const MAX_SENT_DIGITS = 32;

// Teclado during a call: sends one key to the other side (DTMF tone).
const sendDigit = digit => {
  if (!DTMF_KEYS.includes(digit)) return false;
  if (state.active?.phase !== 'in_call' || !twilioCall) return false;
  twilioCall.sendDigits(digit);
  const digits = `${state.active.digits || ''}${digit}`.slice(-MAX_SENT_DIGITS);
  state.active = { ...state.active, digits };
  return true;
};

const toggleMute = () => {
  if (!state.active) return;
  const muted = !state.active.muted;
  state.active = { ...state.active, muted };
  twilioCall?.mute(muted);
};

// ActionCable: a received call starts ringing for the agents of the inbox.
const onRinging = (call, { canRing = true } = {}) => {
  if (!canRing || call?.status !== 'ringing' || call?.direction !== 'inbound')
    return;
  upsertIncoming(call);
};

// ActionCable: someone accepted, the customer picked up or hung up, or the call ended.
const onUpdated = call => {
  if (!call?.id) return;
  if (state.incoming.some(item => item.id === call.id)) upsertIncoming(call);

  const active = state.active?.call;
  if (!active || active.id !== call.id) return;
  mergeActiveCall(call);
  if (call.status === 'in_progress') {
    setInCall();
    return;
  }
  if (TWILIO_LIVE_STATUSES.includes(call.status)) return;
  if (state.active.outbound && state.active.phase !== 'in_call') {
    state.error = OUTBOUND_END_ERRORS[call.status] || '';
  }
  finishActive();
};

// After a page reload, ask for calls that are still ringing.
const restoreRinging = async ({ canRing = true } = {}) => {
  if (!canRing) return;
  try {
    const { data } = await TwilioVoiceCallsAPI.ringing();
    (data?.payload || []).forEach(call => onRinging(call));
  } catch {
    // Nothing to restore; new calls still arrive through ActionCable.
  }
};

const clearError = () => {
  state.error = '';
};

// Voice inboxes the agent can call from, loaded once per page (shared by every "Ligar").
// Empty when calls are not available (no encryption keys or public URL on the server).
const origins = ref([]);
let originsRequest = null;

const loadOrigins = ({ force = false } = {}) => {
  if (originsRequest && !force) return originsRequest;
  originsRequest = TwilioVoiceCallsAPI.origins()
    .then(({ data }) => {
      origins.value = data?.available ? data.payload || [] : [];
    })
    .catch(() => {
      origins.value = [];
      // Try again on the next "Ligar" mount.
      originsRequest = null;
    });
  return originsRequest;
};

export function useTwilioVoiceOrigins() {
  return { origins, loadOrigins };
}

// Test helper: back to a clean state between specs.
export const resetTwilioVoiceCallState = () => {
  origins.value = [];
  originsRequest = null;
  sessionId += 1;
  releaseDevice();
  stopRingtone();
  stopClock();
  ringtone = null;
  state.incoming = [];
  state.active = null;
  state.error = '';
  state.now = Date.now();
};

export function useTwilioVoiceCall() {
  return {
    state,
    ringingCalls,
    elapsedSeconds,
    answer,
    dismiss,
    hangUp,
    dial,
    toggleMute,
    sendDigit,
    onRinging,
    onUpdated,
    restoreRinging,
    clearError,
  };
}
