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
// Transferred ("Transferir"):
//   POST transfer -> the customer hears hold music and only the chosen agent's browser rings
//   -> Atender works like a received call; without an answer the call rings back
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
// Leaving first would end the conference; Twilio closes this leg once the customer has moved.
const TRANSFER_RELEASE_MS = 3000;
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
  // Why the last "Ligar" did not start. The widget clears `error` once shown;
  // this one stays for the Discador, until the next "Ligar".
  dialError: '',
});

let device = null;
let twilioCall = null;
let ringtone = null;
let clock = null;
let sessionId = 0;
// Calls this agent chose to ignore: a reconnection does not ring them again.
const ignoredIds = new Set();

const nowSeconds = () => Math.floor(state.now / 1000);

// A transfer rings for one agent while the call itself is already in progress.
const isWaiting = call =>
  call.status === 'ringing' || call.transfer?.state === 'ringing';

const isStale = call => {
  const since = call.transfer?.started_at || call.created_at;
  return since && since + MAX_RING_SECONDS <= nowSeconds();
};

// The agent whose browser should be in the call now.
const holderOf = call => call.transfer?.to_agent_id || call.agent_id;

const ringingCalls = computed(() =>
  state.incoming.filter(call => isWaiting(call) && !isStale(call))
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
  state.incoming = isWaiting(call) ? [...others, call] : others;
  startClock();
  syncRingtone();
};

const closeDevice = (call, current) => {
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

const releaseDevice = ({ transferred = false } = {}) => {
  const call = twilioCall;
  const current = device;
  twilioCall = null;
  device = null;
  if (!transferred) {
    closeDevice(call, current);
    return;
  }
  call?.mute(true);
  setTimeout(() => closeDevice(call, current), TRANSFER_RELEASE_MS);
};

const finishActive = ({ transferred = false } = {}) => {
  sessionId += 1;
  releaseDevice({ transferred });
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
  contact_blacklisted: 'CONTACT_BLACKLISTED',
  account_paused: 'PAUSED',
  outside_hours: 'OUTSIDE_HOURS',
  call_in_progress: 'BUSY',
  conversation_restricted: 'CONVERSATION_RESTRICTED',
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

// Time for Twilio's own callbacks to set the real status of a lost call first.
const LOST_CALL_REPORT_MS = 3000;

// The browser lost an outbound call before the customer picked up (error, network, Twilio refused it).
// The server must not keep it "dialing" and block the next call; ending an already finished call is a no-op.
const reportLostCall = () => {
  const { outbound, phase, call } = state.active || {};
  if (!outbound || phase === 'in_call' || !call?.id) return;
  setTimeout(
    () => TwilioVoiceCallsAPI.hangup(call.id).catch(() => {}),
    LOST_CALL_REPORT_MS
  );
};

// The Twilio side of the call: picked up, hung up, or failed.
// A call passed on (transfer) or ended here first is no longer current: its events change nothing.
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
    reportLostCall();
    finishActive();
  };
  call.on('disconnect', ended);
  call.on('cancel', ended);
  call.on('reject', ended);
  call.on('error', () => {
    if (!isCurrent()) return;
    state.error = 'FAILED';
    reportLostCall();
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
  state.dialError = '';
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
      state.dialError = state.error;
      finishActive();
    }
    // A call created at the server must not stay "dialing" if the browser gave up.
    if (callId) await TwilioVoiceCallsAPI.hangup(callId).catch(() => {});
    return false;
  }
};

// Gives a transferred call back to who sent it (it rings for them again).
const giveBack = (call, { unable = false } = {}) =>
  TwilioVoiceCallsAPI.declineTransfer(call.id, { unable }).catch(() => {});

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
      // No microphone or no connection: do not leave the customer on hold until the timeout.
      if (call.transfer && state.error !== 'TAKEN')
        giveBack(call, { unable: true });
    }
    // Not connected in time: the server gives the call back to the queue (ACCEPT_WINDOW).
    return false;
  }
};

// "Ignorar": hides the popup for this agent; the call keeps ringing for the others.
// A transfer rings for this agent only, so refusing it tells the server.
const dismiss = call => {
  state.incoming = state.incoming.filter(item => item.id !== call.id);
  syncRingtone();
  if (call.transfer) giveBack(call);
  else ignoredIds.add(call.id);
};

const hangUp = async () => {
  if (!state.active) return;
  // While dialing, the call may not have an id yet: `dial` hangs it up when the server replies.
  const { call, phase } = state.active;
  const callId = call?.id;
  finishActive();
  if (!callId) return;
  // Gave up before joining a transferred call: the customer is still on hold.
  if (phase === 'connecting' && call.transfer) {
    await giveBack(call);
    return;
  }
  await TwilioVoiceCallsAPI.hangup(callId).catch(() => {});
};

// Reasons of the server (TwilioVoice::Transfer) shown when "Transferir" fails.
const TRANSFER_ERRORS = {
  not_transferable: 'TRANSFER_UNAVAILABLE',
  not_inbox_member: 'TRANSFER_AGENT_UNAVAILABLE',
  agent_unavailable: 'TRANSFER_AGENT_UNAVAILABLE',
  agent_busy: 'TRANSFER_AGENT_BUSY',
};

// "Transferir": passes the live call to another agent of the inbox and frees this one.
const transfer = async agentId => {
  const callId = state.active?.call?.id;
  if (state.active?.phase !== 'in_call' || !callId) return false;
  if (state.active.transferring) return false;
  const session = sessionId;
  state.active = { ...state.active, transferring: true };
  try {
    await TwilioVoiceCallsAPI.transfer(callId, agentId);
    if (session === sessionId) finishActive({ transferred: true });
    return true;
  } catch (error) {
    state.error =
      TRANSFER_ERRORS[error?.response?.data?.error] || 'TRANSFER_FAILED';
    if (session === sessionId) {
      state.active = { ...state.active, transferring: false };
    }
    return false;
  }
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

// ActionCable: a received call starts ringing for the agents of the inbox,
// or a transferred one for this agent. The agent's status does not matter.
const onRinging = call => {
  if (call?.transfer?.state === 'ringing') {
    upsertIncoming(call);
    return;
  }
  if (call?.status !== 'ringing' || call?.direction !== 'inbound') return;
  upsertIncoming(call);
};

// ActionCable: someone accepted, the customer picked up or hung up, the call was
// transferred, or it ended. `agentId` is the agent of this browser.
const onUpdated = (call, { agentId = null } = {}) => {
  if (!call?.id) return;
  const movedOn =
    !!agentId && !!holderOf(call) && holderOf(call) !== Number(agentId);
  if (state.incoming.some(item => item.id === call.id)) {
    if (call.transfer && movedOn) {
      state.incoming = state.incoming.filter(item => item.id !== call.id);
      syncRingtone();
    } else {
      upsertIncoming(call);
    }
  }

  const active = state.active?.call;
  if (!active || active.id !== call.id) return;
  if (call.status === 'in_progress' && movedOn) {
    finishActive({ transferred: true });
    return;
  }
  mergeActiveCall(call);
  if (call.status === 'in_progress') {
    // With a transfer pending, this browser is still joining.
    if (!call.transfer) setInCall();
    return;
  }
  if (TWILIO_LIVE_STATUSES.includes(call.status)) return;
  if (state.active.outbound && state.active.phase !== 'in_call') {
    state.error = OUTBOUND_END_ERRORS[call.status] || '';
  }
  finishActive();
};

// After a page reload or a reconnection, ask for calls that are still ringing.
const restoreRinging = async () => {
  try {
    const { data } = await TwilioVoiceCallsAPI.ringing();
    (data?.payload || [])
      .filter(call => call.transfer || !ignoredIds.has(call.id))
      .forEach(call => onRinging(call));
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
  ignoredIds.clear();
  state.incoming = [];
  state.active = null;
  state.error = '';
  state.dialError = '';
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
    transfer,
    sendDigit,
    onRinging,
    onUpdated,
    restoreRinging,
    clearError,
  };
}
