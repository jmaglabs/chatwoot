import { createConsumer } from '@rails/actioncable';

// One side of a conversation video call (agent dashboard or contact page).
// Audio and video go peer to peer (WebRTC); VideoCallChannel only relays the signaling:
//   - each side says "hello" when it joins;
//   - only the agent makes offers (no glare): on the contact's hello it starts a fresh connection;
//   - the contact answers the latest offer; ICE candidates go both ways (trickle).
//   - every offer has an id; answers and candidates of an older offer are ignored.
// If the network drops, the agent offers again with an ICE restart; the contact asks with "hello".

export const PEER_STATES = {
  IDLE: 'idle',
  WAITING: 'waiting',
  CONNECTING: 'connecting',
  CONNECTED: 'connected',
  RECONNECTING: 'reconnecting',
  ENDED: 'ended',
  FAILED: 'failed',
};

const DISCONNECT_GRACE_MS = 5000;
const MAX_RESTARTS = 3;

export default class VideoCallPeer {
  constructor({
    role,
    params,
    iceServers = [],
    websocketURL,
    onState = () => {},
    onRemoteStream = () => {},
    onRemoteMedia = () => {},
    onServerEvent = () => {},
    consumerFactory = createConsumer,
    peerFactory = config => new RTCPeerConnection(config),
  }) {
    this.role = role;
    this.params = params;
    this.iceServers = iceServers;
    this.websocketURL = websocketURL;
    this.onState = onState;
    this.onRemoteStream = onRemoteStream;
    this.onRemoteMedia = onRemoteMedia;
    this.onServerEvent = onServerEvent;
    this.consumerFactory = consumerFactory;
    this.peerFactory = peerFactory;
    this.pc = null;
    this.pendingCandidates = [];
    this.negotiationId = null;
    this.restarts = 0;
    this.graceTimer = null;
    this.state = PEER_STATES.IDLE;
    this.media = { audio: true, video: true };
  }

  get isAgent() {
    return this.role === 'agent';
  }

  setState(state) {
    if (this.state === state) return;
    if (this.state === PEER_STATES.ENDED) return;
    this.state = state;
    this.onState(state);
  }

  start(localStream) {
    this.localStream = localStream;
    this.setState(PEER_STATES.WAITING);
    this.consumer = this.consumerFactory(
      this.websocketURL ? `${this.websocketURL}/cable` : undefined
    );
    this.subscription = this.consumer.subscriptions.create(
      { channel: 'VideoCallChannel', ...this.params },
      {
        connected: () => this.send('hello', { media: this.media }),
        rejected: () => this.end(),
        received: data => this.receive(data),
      }
    );
  }

  send(kind, payload = null) {
    this.subscription?.perform('signal', { kind, payload });
  }

  receive({ from, kind, payload } = {}) {
    if (from === this.role) return;
    if (from === 'server') {
      if (kind === 'ended') this.end();
      this.onServerEvent(kind);
      return;
    }
    const handler = {
      hello: () => this.onHello(payload),
      offer: () => this.onOffer(payload),
      answer: () => this.onAnswer(payload),
      ice: () => this.onIce(payload),
      bye: () => this.onBye(),
      media: () => this.onRemoteMedia(payload || {}),
    }[kind];
    if (handler) handler();
  }

  onHello(payload) {
    if (payload?.media) this.onRemoteMedia(payload.media);
    if (this.isAgent) {
      this.restarts = 0;
      // The contact may have joined after our hello: repeat the camera state.
      this.send('media', this.media);
      this.makeOffer();
    } else {
      // The agent (re)joined: ask for a fresh offer.
      this.send('hello', { media: this.media });
    }
  }

  newConnection(negotiationId) {
    this.closeConnection();
    this.negotiationId = negotiationId;
    const pc = this.peerFactory({ iceServers: this.iceServers });
    this.pc = pc;
    this.pendingCandidates = [];
    this.localStream?.getTracks().forEach(track => {
      pc.addTrack(track, this.localStream);
    });
    pc.onicecandidate = event => {
      if (event.candidate && pc === this.pc) {
        this.send('ice', {
          id: negotiationId,
          candidate: event.candidate.toJSON(),
        });
      }
    };
    pc.ontrack = event => {
      if (pc !== this.pc) return;
      const [stream] = event.streams;
      this.onRemoteStream(stream || new MediaStream([event.track]));
    };
    pc.onconnectionstatechange = () => {
      if (pc === this.pc) this.onConnectionState(pc.connectionState);
    };
    return pc;
  }

  async makeOffer() {
    if (this.state === PEER_STATES.ENDED) return;
    this.setState(PEER_STATES.CONNECTING);
    const id = `${Date.now().toString(36)}${Math.random().toString(36).slice(2, 8)}`;
    const pc = this.newConnection(id);
    try {
      // Without a local camera the offer must still ask for the contact video.
      if (!this.localStream?.getTracks().some(({ kind }) => kind === 'video')) {
        pc.addTransceiver('video', { direction: 'recvonly' });
      }
      const offer = await pc.createOffer();
      if (pc !== this.pc) return;
      await pc.setLocalDescription(offer);
      this.send('offer', { id, type: offer.type, sdp: offer.sdp });
    } catch (error) {
      this.setState(PEER_STATES.FAILED);
    }
  }

  async onOffer(payload) {
    if (this.isAgent || !payload?.sdp) return;
    this.setState(PEER_STATES.CONNECTING);
    const pc = this.newConnection(payload.id);
    try {
      await pc.setRemoteDescription({ type: 'offer', sdp: payload.sdp });
      await this.flushCandidates(pc);
      const answer = await pc.createAnswer();
      if (pc !== this.pc) return;
      await pc.setLocalDescription(answer);
      this.send('answer', {
        id: payload.id,
        type: answer.type,
        sdp: answer.sdp,
      });
    } catch (error) {
      this.setState(PEER_STATES.FAILED);
    }
  }

  async onAnswer(payload) {
    const pc = this.pc;
    if (!this.isAgent || !pc || !payload?.sdp) return;
    if (payload.id !== this.negotiationId) return;
    if (pc.signalingState !== 'have-local-offer') return;
    try {
      await pc.setRemoteDescription({ type: 'answer', sdp: payload.sdp });
      await this.flushCandidates(pc);
    } catch (error) {
      this.setState(PEER_STATES.FAILED);
    }
  }

  async onIce(payload) {
    const candidate = payload?.candidate;
    const pc = this.pc;
    if (!candidate || !pc || payload.id !== this.negotiationId) return;
    if (!pc.remoteDescription) {
      this.pendingCandidates.push(candidate);
      return;
    }
    try {
      await pc.addIceCandidate(candidate);
    } catch (error) {
      // Candidate of an older negotiation: safe to ignore.
    }
  }

  async flushCandidates(pc) {
    const candidates = this.pendingCandidates;
    this.pendingCandidates = [];
    await Promise.all(
      candidates.map(candidate => pc.addIceCandidate(candidate).catch(() => {}))
    );
  }

  onBye() {
    this.closeConnection();
    this.onRemoteStream(null);
    this.setState(PEER_STATES.WAITING);
  }

  onConnectionState(connectionState) {
    clearTimeout(this.graceTimer);
    if (connectionState === 'connected') {
      this.restarts = 0;
      this.setState(PEER_STATES.CONNECTED);
    } else if (connectionState === 'disconnected') {
      this.setState(PEER_STATES.RECONNECTING);
      this.graceTimer = setTimeout(() => this.retry(), DISCONNECT_GRACE_MS);
    } else if (connectionState === 'failed') {
      this.retry();
    }
  }

  retry() {
    if (this.state === PEER_STATES.ENDED) return;
    if (this.restarts >= MAX_RESTARTS) {
      this.setState(PEER_STATES.FAILED);
      return;
    }
    this.restarts += 1;
    this.setState(PEER_STATES.RECONNECTING);
    if (this.isAgent) this.makeOffer();
    else this.send('hello', { media: this.media });
  }

  setMedia(kind, enabled) {
    this.media = { ...this.media, [kind]: enabled };
    this.localStream?.getTracks().forEach(track => {
      if (track.kind === kind) track.enabled = enabled;
    });
    this.send('media', this.media);
  }

  closeConnection() {
    clearTimeout(this.graceTimer);
    if (!this.pc) return;
    const pc = this.pc;
    this.pc = null;
    pc.onicecandidate = null;
    pc.ontrack = null;
    pc.onconnectionstatechange = null;
    pc.close();
  }

  end() {
    this.setState(PEER_STATES.ENDED);
    this.stop();
  }

  stop() {
    this.closeConnection();
    // No subscription.unsubscribe(): ActionCable logs the unsubscribe
    // identifier (with the tokens) at info level. Closing the socket ends the
    // subscription on the server without that log line.
    this.subscription = null;
    this.consumer?.disconnect();
    this.consumer = null;
    this.localStream?.getTracks().forEach(track => track.stop());
    this.localStream = null;
  }
}

const VIDEO_CONSTRAINTS = {
  width: { ideal: 640 },
  height: { ideal: 480 },
  facingMode: 'user',
};

export const mediaErrorCode = error => {
  // Only our own string codes: a DOMException also has a numeric legacy
  // `code` (NotFoundError is 8), which must fall through to the name checks.
  if (typeof error?.code === 'string' && error.code) return error.code;
  if (['NotAllowedError', 'SecurityError'].includes(error?.name)) {
    return 'PERMISSION';
  }
  if (['NotFoundError', 'OverconstrainedError'].includes(error?.name)) {
    return 'NO_DEVICE';
  }
  if (['NotReadableError', 'AbortError'].includes(error?.name)) {
    return 'IN_USE';
  }
  return 'UNSUPPORTED';
};

// Camera and microphone; without a camera the call goes on with audio only.
// A denied permission is not downgraded: the person must allow it.
export const openLocalMedia = async (mediaDevices = navigator.mediaDevices) => {
  if (!mediaDevices?.getUserMedia || typeof RTCPeerConnection === 'undefined') {
    const error = new Error('unsupported');
    error.code = 'UNSUPPORTED';
    throw error;
  }
  try {
    return await mediaDevices.getUserMedia({
      audio: true,
      video: VIDEO_CONSTRAINTS,
    });
  } catch (error) {
    if (mediaErrorCode(error) !== 'NO_DEVICE') throw error;
    return mediaDevices.getUserMedia({ audio: true, video: false });
  }
};
