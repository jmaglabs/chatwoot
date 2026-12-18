import VideoCallPeer, {
  PEER_STATES,
  mediaErrorCode,
  openLocalMedia,
} from '../VideoCallPeer';

/* eslint-disable class-methods-use-this */
class FakePeerConnection {
  constructor(config) {
    this.config = config;
    this.tracks = [];
    this.transceivers = [];
    this.candidates = [];
    this.remoteDescription = null;
    this.signalingState = 'stable';
    this.connectionState = 'new';
    this.closed = false;
  }

  addTrack(track) {
    this.tracks.push(track);
  }

  addTransceiver(kind, options) {
    this.transceivers.push({ kind, ...options });
  }

  async createOffer() {
    return { type: 'offer', sdp: 'offer-sdp' };
  }

  async createAnswer() {
    return { type: 'answer', sdp: 'answer-sdp' };
  }

  async setLocalDescription(description) {
    this.localDescription = description;
    if (description.type === 'offer') this.signalingState = 'have-local-offer';
  }

  async setRemoteDescription(description) {
    this.remoteDescription = description;
    this.signalingState = 'stable';
  }

  async addIceCandidate(candidate) {
    this.candidates.push(candidate);
  }

  close() {
    this.closed = true;
  }
}
/* eslint-enable class-methods-use-this */

const flush = () =>
  new Promise(resolve => {
    setTimeout(resolve, 0);
  });

const buildPeer = (role, { withCamera = false } = {}) => {
  const sent = [];
  const subscription = {
    perform: vi.fn((action, data) => sent.push(data)),
    unsubscribe: vi.fn(),
  };
  const consumer = {
    subscriptions: {
      create: vi.fn((params, handlers) => {
        subscription.params = params;
        subscription.handlers = handlers;
        return subscription;
      }),
    },
    disconnect: vi.fn(),
  };
  const connections = [];
  const states = [];
  const peer = new VideoCallPeer({
    role,
    params: role === 'agent' ? { call_id: 1 } : { token: 'abc' },
    iceServers: [{ urls: 'stun:stun.example.com' }],
    consumerFactory: () => consumer,
    peerFactory: config => {
      const pc = new FakePeerConnection(config);
      connections.push(pc);
      return pc;
    },
    onState: state => states.push(state),
  });
  const track = { kind: 'audio', enabled: true, stop: vi.fn() };
  const camera = { kind: 'video', enabled: true, stop: vi.fn() };
  const stream = { getTracks: () => (withCamera ? [track, camera] : [track]) };
  peer.start(stream);
  return { peer, sent, subscription, consumer, connections, states, track };
};

describe('VideoCallPeer', () => {
  it('subscribes to the room and says hello when connected', () => {
    const { subscription, sent } = buildPeer('guest');

    expect(subscription.params).toEqual({
      channel: 'VideoCallChannel',
      token: 'abc',
    });
    subscription.handlers.connected();
    expect(sent[0]).toEqual({
      kind: 'hello',
      payload: { media: { audio: true, video: true } },
    });
  });

  it('agent answers the contact hello with an offer and applies the matching answer', async () => {
    const { subscription, sent, connections } = buildPeer('agent');

    subscription.handlers.received({ from: 'guest', kind: 'hello' });
    await flush();

    const offer = sent.find(message => message.kind === 'offer');
    expect(offer.payload).toMatchObject({ type: 'offer', sdp: 'offer-sdp' });
    expect(connections[0].config.iceServers).toEqual([
      { urls: 'stun:stun.example.com' },
    ]);

    subscription.handlers.received({
      from: 'guest',
      kind: 'answer',
      payload: { id: 'old', type: 'answer', sdp: 'stale' },
    });
    await flush();
    expect(connections[0].remoteDescription).toBeNull();

    subscription.handlers.received({
      from: 'guest',
      kind: 'answer',
      payload: { id: offer.payload.id, type: 'answer', sdp: 'answer-sdp' },
    });
    await flush();
    expect(connections[0].remoteDescription).toEqual({
      type: 'answer',
      sdp: 'answer-sdp',
    });
  });

  it('agent repeats its camera state to a contact that joins after it', async () => {
    const { peer, subscription, sent } = buildPeer('agent');
    peer.media = { audio: true, video: false };
    subscription.handlers.connected();
    sent.length = 0;

    subscription.handlers.received({ from: 'guest', kind: 'hello' });
    await flush();

    expect(sent.map(message => message.kind)).toEqual(['media', 'offer']);
    expect(sent[0].payload).toEqual({ audio: true, video: false });
  });

  it('agent without a camera still asks for the contact video', async () => {
    const { subscription, connections } = buildPeer('agent');

    subscription.handlers.received({ from: 'guest', kind: 'hello' });
    await flush();

    expect(connections[0].transceivers).toEqual([
      { kind: 'video', direction: 'recvonly' },
    ]);
  });

  it('agent with a camera does not add a second video line', async () => {
    const { subscription, connections } = buildPeer('agent', {
      withCamera: true,
    });

    subscription.handlers.received({ from: 'guest', kind: 'hello' });
    await flush();

    expect(connections[0].tracks.map(track => track.kind)).toEqual([
      'audio',
      'video',
    ]);
    expect(connections[0].transceivers).toEqual([]);
  });

  it('contact answers offers, queues early candidates and asks for an offer on agent hello', async () => {
    const { subscription, sent, connections } = buildPeer('guest');

    subscription.handlers.received({ from: 'agent', kind: 'hello' });
    expect(sent.at(-1).kind).toBe('hello');

    subscription.handlers.received({
      from: 'agent',
      kind: 'offer',
      payload: { id: 'n1', type: 'offer', sdp: 'offer-sdp' },
    });
    subscription.handlers.received({
      from: 'agent',
      kind: 'ice',
      payload: { id: 'n1', candidate: { candidate: 'c1' } },
    });
    subscription.handlers.received({
      from: 'agent',
      kind: 'ice',
      payload: { id: 'other', candidate: { candidate: 'ignored' } },
    });
    await flush();

    expect(sent.at(-1)).toEqual({
      kind: 'answer',
      payload: { id: 'n1', type: 'answer', sdp: 'answer-sdp' },
    });
    expect(connections[0].candidates).toEqual([{ candidate: 'c1' }]);
  });

  it('ignores its own echo and ends when the server closes the room', () => {
    const { subscription, states, track, consumer } = buildPeer('guest');

    subscription.handlers.received({ from: 'guest', kind: 'hello' });
    subscription.handlers.received({ from: 'server', kind: 'ended' });

    expect(states.at(-1)).toBe(PEER_STATES.ENDED);
    expect(track.stop).toHaveBeenCalled();
    expect(consumer.disconnect).toHaveBeenCalled();
  });

  it('leaves by closing the socket, never by an unsubscribe that logs the tokens', () => {
    const { peer, subscription, consumer } = buildPeer('agent');

    peer.end();

    expect(subscription.unsubscribe).not.toHaveBeenCalled();
    expect(consumer.disconnect).toHaveBeenCalledTimes(1);
  });

  it('turns tracks on and off and tells the other side', () => {
    const { peer, sent, track } = buildPeer('agent');

    peer.setMedia('audio', false);

    expect(track.enabled).toBe(false);
    expect(sent.at(-1)).toEqual({
      kind: 'media',
      payload: { audio: false, video: true },
    });
  });

  it('goes back to waiting when the other side leaves', async () => {
    const { subscription, states, connections } = buildPeer('agent');
    subscription.handlers.received({ from: 'guest', kind: 'hello' });
    await flush();

    subscription.handlers.received({ from: 'guest', kind: 'bye' });

    expect(connections[0].closed).toBe(true);
    expect(states.at(-1)).toBe(PEER_STATES.WAITING);
  });
});

describe('openLocalMedia', () => {
  it('falls back to audio only when there is no camera', async () => {
    window.RTCPeerConnection = FakePeerConnection;
    const audioOnly = { getTracks: () => [] };
    const getUserMedia = vi
      .fn()
      .mockRejectedValueOnce(
        Object.assign(new Error('x'), { name: 'NotFoundError' })
      )
      .mockResolvedValueOnce(audioOnly);

    await expect(openLocalMedia({ getUserMedia })).resolves.toBe(audioOnly);
    expect(getUserMedia).toHaveBeenLastCalledWith({
      audio: true,
      video: false,
    });
  });

  it('falls back to audio only for a real DOMException with a numeric code', async () => {
    window.RTCPeerConnection = FakePeerConnection;
    const audioOnly = { getTracks: () => [] };
    const noCamera = Object.assign(new Error('x'), {
      name: 'NotFoundError',
      code: 8,
    });
    const getUserMedia = vi
      .fn()
      .mockRejectedValueOnce(noCamera)
      .mockResolvedValueOnce(audioOnly);

    expect(mediaErrorCode(noCamera)).toBe('NO_DEVICE');
    await expect(openLocalMedia({ getUserMedia })).resolves.toBe(audioOnly);
    expect(getUserMedia).toHaveBeenCalledTimes(2);
  });

  it('keeps its own string codes', () => {
    expect(mediaErrorCode({ code: 'UNSUPPORTED' })).toBe('UNSUPPORTED');
    expect(mediaErrorCode({ name: 'NotAllowedError', code: 18 })).toBe(
      'PERMISSION'
    );
  });

  it('does not downgrade a denied permission', async () => {
    window.RTCPeerConnection = FakePeerConnection;
    const denied = Object.assign(new Error('x'), { name: 'NotAllowedError' });
    const getUserMedia = vi.fn().mockRejectedValue(denied);

    await expect(openLocalMedia({ getUserMedia })).rejects.toBe(denied);
    expect(mediaErrorCode(denied)).toBe('PERMISSION');
    expect(getUserMedia).toHaveBeenCalledTimes(1);
  });
});
