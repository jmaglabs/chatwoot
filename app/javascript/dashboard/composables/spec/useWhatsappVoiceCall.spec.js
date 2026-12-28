import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import {
  useWhatsappVoiceCall,
  formatCallDuration,
  resetWhatsappVoiceCallState,
} from '../useWhatsappVoiceCall';

vi.mock('dashboard/api/whatsappVoiceCalls', () => ({
  default: {
    ringing: vi.fn(),
    show: vi.fn(),
    preAccept: vi.fn(),
    accept: vi.fn(),
    reject: vi.fn(),
    terminate: vi.fn(),
    dial: vi.fn(),
  },
}));

class FakePeerConnection {
  constructor(config) {
    this.config = config;
    this.iceGatheringState = 'complete';
    this.iceConnectionState = 'connected';
    this.connectionState = 'connected';
    this.localDescription = null;
    this.tracks = [];
    FakePeerConnection.last = this;
  }

  setRemoteDescription(description) {
    this.remoteDescription = description;
    return Promise.resolve();
  }

  addTrack(track) {
    this.tracks.push(track);
  }

  createOffer() {
    this.offerCreated = true;
    return Promise.resolve({ type: 'offer', sdp: 'v=0 offer' });
  }

  createAnswer() {
    this.answerCreated = true;
    return Promise.resolve({ type: 'answer', sdp: 'v=0 answer' });
  }

  setLocalDescription(description) {
    this.localDescription = description;
    return Promise.resolve();
  }

  addEventListener(type, handler) {
    this.listeners = { ...this.listeners, [type]: handler };
  }

  close() {
    this.closed = true;
  }
}

const buildTrack = () => ({ enabled: true, stop: vi.fn() });

const ringingCall = (overrides = {}) => ({
  id: 7,
  account_id: 1,
  inbox_id: 3,
  inbox_name: 'WhatsApp Oficial',
  conversation_id: 42,
  status: 'ringing',
  contact: { name: 'Maria Cliente', phone_number: '+5511999990000' },
  ring_expires_at: Math.floor(Date.now() / 1000) + 60,
  ...overrides,
});

describe('useWhatsappVoiceCall', () => {
  let track;

  beforeEach(() => {
    resetWhatsappVoiceCallState();
    vi.clearAllMocks();
    track = buildTrack();
    global.RTCPeerConnection = FakePeerConnection;
    global.Audio = vi.fn().mockImplementation(() => ({
      play: vi.fn().mockResolvedValue(),
      pause: vi.fn(),
      loop: false,
      paused: true,
    }));
    Object.defineProperty(global.navigator, 'mediaDevices', {
      configurable: true,
      value: {
        getUserMedia: vi.fn().mockResolvedValue({
          getTracks: () => [track],
          getAudioTracks: () => [track],
        }),
      },
    });
  });

  afterEach(() => {
    resetWhatsappVoiceCallState();
  });

  it('formats call durations like the call log', () => {
    expect(formatCallDuration(0)).toBe('0:00');
    expect(formatCallDuration(135)).toBe('2:15');
    expect(formatCallDuration(3725)).toBe('1:02:05');
  });

  it('rings when a call arrives', () => {
    const { onRinging, ringingCalls } = useWhatsappVoiceCall();

    onRinging(ringingCall());

    expect(ringingCalls.value.map(call => call.id)).toEqual([7]);
    expect(global.Audio.mock.results[0].value.play).toHaveBeenCalled();
  });

  it('does not play the ringtone while the agent is in another call', async () => {
    WhatsappVoiceCallsAPI.show.mockResolvedValue({
      data: { ...ringingCall(), sdp_offer: 'v=0 offer' },
    });
    WhatsappVoiceCallsAPI.preAccept.mockResolvedValue({ data: {} });
    WhatsappVoiceCallsAPI.accept.mockResolvedValue({
      data: ringingCall({ status: 'in_progress' }),
    });
    const { answer, onRinging } = useWhatsappVoiceCall();
    await answer(ringingCall());
    global.Audio.mockClear();

    onRinging(ringingCall({ id: 8 }));

    expect(global.Audio).not.toHaveBeenCalled();
  });

  it('stops ringing when another agent takes the call', () => {
    const { onRinging, onUpdated, ringingCalls } = useWhatsappVoiceCall();
    onRinging(ringingCall());

    onUpdated(ringingCall({ status: 'accepting', agent_id: 99 }));

    expect(ringingCalls.value).toHaveLength(0);
  });

  it('ignores calls whose ring window already passed', () => {
    const { onRinging, ringingCalls } = useWhatsappVoiceCall();
    onRinging(ringingCall({ ring_expires_at: 1 }));
    expect(ringingCalls.value).toHaveLength(0);
  });

  it('answers: SDP answer -> pre_accept -> accept, and only then opens the mic', async () => {
    WhatsappVoiceCallsAPI.show.mockResolvedValue({
      data: { ...ringingCall(), sdp_offer: 'v=0 offer' },
    });
    WhatsappVoiceCallsAPI.preAccept.mockImplementation(() => {
      expect(track.enabled).toBe(false);
      return Promise.resolve({ data: ringingCall({ status: 'accepting' }) });
    });
    WhatsappVoiceCallsAPI.accept.mockResolvedValue({
      data: ringingCall({ status: 'in_progress' }),
    });

    const { answer, state } = useWhatsappVoiceCall();
    const result = await answer(ringingCall());

    expect(result).toBe(true);
    expect(FakePeerConnection.last.remoteDescription).toEqual({
      type: 'offer',
      sdp: 'v=0 offer',
    });
    expect(FakePeerConnection.last.config).toEqual({ iceServers: [] });
    expect(WhatsappVoiceCallsAPI.preAccept).toHaveBeenCalledWith(
      7,
      'v=0 answer'
    );
    expect(WhatsappVoiceCallsAPI.accept).toHaveBeenCalledWith(7);
    expect(track.enabled).toBe(true);
    expect(state.active.phase).toBe('in_call');
  });

  it('reports a call taken by another agent and releases the microphone', async () => {
    WhatsappVoiceCallsAPI.show.mockResolvedValue({
      data: { ...ringingCall(), sdp_offer: 'v=0 offer' },
    });
    WhatsappVoiceCallsAPI.preAccept.mockRejectedValue({
      response: { status: 409 },
    });

    const { answer, state } = useWhatsappVoiceCall();
    const result = await answer(ringingCall());

    expect(result).toBe(false);
    expect(state.error).toBe('TAKEN');
    expect(state.active).toBeNull();
    expect(track.stop).toHaveBeenCalled();
    expect(WhatsappVoiceCallsAPI.terminate).not.toHaveBeenCalled();
  });

  it('hangs up at Meta when accept fails after pre_accept', async () => {
    WhatsappVoiceCallsAPI.show.mockResolvedValue({
      data: { ...ringingCall(), sdp_offer: 'v=0 offer' },
    });
    WhatsappVoiceCallsAPI.preAccept.mockResolvedValue({ data: {} });
    WhatsappVoiceCallsAPI.accept.mockRejectedValue({
      response: { status: 422 },
    });
    WhatsappVoiceCallsAPI.terminate.mockResolvedValue({ data: {} });

    const { answer, state } = useWhatsappVoiceCall();
    await answer(ringingCall());

    expect(state.error).toBe('FAILED');
    expect(WhatsappVoiceCallsAPI.terminate).toHaveBeenCalledWith(7);
  });

  it('explains a blocked microphone', async () => {
    WhatsappVoiceCallsAPI.show.mockResolvedValue({
      data: { ...ringingCall(), sdp_offer: 'v=0 offer' },
    });
    navigator.mediaDevices.getUserMedia.mockRejectedValue({
      name: 'NotAllowedError',
    });

    const { answer, state } = useWhatsappVoiceCall();
    await answer(ringingCall());

    expect(state.error).toBe('MIC_BLOCKED');
    expect(WhatsappVoiceCallsAPI.preAccept).not.toHaveBeenCalled();
  });

  it('mutes, hangs up and closes the connection', async () => {
    WhatsappVoiceCallsAPI.show.mockResolvedValue({
      data: { ...ringingCall(), sdp_offer: 'v=0 offer' },
    });
    WhatsappVoiceCallsAPI.preAccept.mockResolvedValue({ data: {} });
    WhatsappVoiceCallsAPI.accept.mockResolvedValue({
      data: ringingCall({ status: 'in_progress' }),
    });
    WhatsappVoiceCallsAPI.terminate.mockResolvedValue({ data: {} });

    const { answer, toggleMute, hangUp, state } = useWhatsappVoiceCall();
    await answer(ringingCall());
    const peer = FakePeerConnection.last;

    toggleMute();
    expect(track.enabled).toBe(false);
    expect(state.active.muted).toBe(true);

    await hangUp();
    expect(WhatsappVoiceCallsAPI.terminate).toHaveBeenCalledWith(7);
    expect(peer.closed).toBe(true);
    expect(state.active).toBeNull();
  });

  it('ends the call bar when the customer hangs up', async () => {
    WhatsappVoiceCallsAPI.show.mockResolvedValue({
      data: { ...ringingCall(), sdp_offer: 'v=0 offer' },
    });
    WhatsappVoiceCallsAPI.preAccept.mockResolvedValue({ data: {} });
    WhatsappVoiceCallsAPI.accept.mockResolvedValue({
      data: ringingCall({ status: 'in_progress' }),
    });

    const { answer, onUpdated, state } = useWhatsappVoiceCall();
    await answer(ringingCall());

    onUpdated(ringingCall({ status: 'completed', duration_seconds: 30 }));

    expect(state.active).toBeNull();
  });

  it('rejects a ringing call', async () => {
    WhatsappVoiceCallsAPI.reject.mockResolvedValue({ data: {} });
    const { onRinging, reject, ringingCalls } = useWhatsappVoiceCall();
    onRinging(ringingCall());

    await reject(ringingCall());

    expect(WhatsappVoiceCallsAPI.reject).toHaveBeenCalledWith(7);
    expect(ringingCalls.value).toHaveLength(0);
  });

  it('restores calls that are still ringing after a reload', async () => {
    WhatsappVoiceCallsAPI.ringing.mockResolvedValue({
      data: { payload: [ringingCall()] },
    });
    const { restoreRinging, ringingCalls } = useWhatsappVoiceCall();

    await restoreRinging();

    expect(ringingCalls.value.map(call => call.id)).toEqual([7]);
  });

  describe('two agents with Chatwoot open', () => {
    // The call state lives in the module: a fresh import is another browser.
    const openScreen = async () => {
      vi.resetModules();
      const screen = await import('../useWhatsappVoiceCall');
      return screen.useWhatsappVoiceCall();
    };
    let first;
    let second;
    let owner;

    beforeEach(async () => {
      owner = null;
      first = await openScreen();
      second = await openScreen();
      WhatsappVoiceCallsAPI.show.mockImplementation(() =>
        Promise.resolve({ data: { ...ringingCall(), sdp_offer: 'v=0 offer' } })
      );
      // Like the server: the first claim wins and the next one gets 409.
      WhatsappVoiceCallsAPI.preAccept.mockImplementation(() => {
        if (owner) {
          return Promise.reject(
            Object.assign(new Error('taken'), { response: { status: 409 } })
          );
        }
        owner = 'taken';
        return Promise.resolve({ data: ringingCall({ status: 'accepting' }) });
      });
      WhatsappVoiceCallsAPI.accept.mockResolvedValue({
        data: ringingCall({ status: 'in_progress' }),
      });
      [first, second].forEach(screen => screen.onRinging(ringingCall()));
    });

    it('rings on both and stops on the other one when the first answers', async () => {
      expect(first.ringingCalls.value).toHaveLength(1);
      expect(second.ringingCalls.value).toHaveLength(1);

      expect(await first.answer(ringingCall())).toBe(true);
      const taken = ringingCall({ status: 'accepting', agent_id: 1 });
      [first, second].forEach(screen => screen.onUpdated(taken));

      expect(first.state.active.phase).toBe('in_call');
      expect(second.ringingCalls.value).toHaveLength(0);
      expect(second.state.active).toBeNull();
    });

    it('gives the call to only one when both click at the same time', async () => {
      const results = await Promise.all([
        first.answer(ringingCall()),
        second.answer(ringingCall()),
      ]);

      expect(results).toEqual([true, false]);
      expect(first.state.active.phase).toBe('in_call');
      expect(second.state.active).toBeNull();
      expect(second.state.error).toBe('TAKEN');
      expect(second.ringingCalls.value).toHaveLength(0);
      expect(WhatsappVoiceCallsAPI.accept).toHaveBeenCalledTimes(1);
      expect(WhatsappVoiceCallsAPI.terminate).not.toHaveBeenCalled();
    });
  });

  describe('calls made by the agent', () => {
    const outboundCall = (overrides = {}) => ({
      id: 9,
      direction: 'outbound',
      status: 'dialing',
      conversation_id: 42,
      contact: { name: 'Maria Cliente' },
      ...overrides,
    });

    it('sends the browser offer and talks once the customer picks up', async () => {
      WhatsappVoiceCallsAPI.dial.mockImplementation(() => {
        expect(track.enabled).toBe(false);
        return Promise.resolve({ data: outboundCall() });
      });
      WhatsappVoiceCallsAPI.show.mockResolvedValue({
        data: outboundCall({ status: 'in_progress', sdp_answer: 'v=0 meta' }),
      });

      const { dial, state } = useWhatsappVoiceCall();
      const result = await dial({ conversationId: 42 });

      expect(result).toBe(true);
      expect(WhatsappVoiceCallsAPI.dial).toHaveBeenCalledWith(42, 'v=0 offer');
      expect(FakePeerConnection.last.config).toEqual({ iceServers: [] });
      expect(FakePeerConnection.last.remoteDescription).toEqual({
        type: 'answer',
        sdp: 'v=0 meta',
      });
      expect(track.enabled).toBe(true);
      expect(state.active.phase).toBe('in_call');
      expect(state.active.startedAt).not.toBeNull();
    });

    it('keeps the mic off when Meta answers before the customer picks up', async () => {
      WhatsappVoiceCallsAPI.dial.mockResolvedValue({ data: outboundCall() });
      let micBeforePickUp = null;
      WhatsappVoiceCallsAPI.show
        .mockResolvedValueOnce({
          data: outboundCall({ status: 'dialing', sdp_answer: 'v=0 meta' }),
        })
        .mockImplementationOnce(() => {
          micBeforePickUp = track.enabled;
          return Promise.resolve({
            data: outboundCall({
              status: 'in_progress',
              sdp_answer: 'v=0 meta',
            }),
          });
        });

      const { dial, state } = useWhatsappVoiceCall();
      expect(await dial({ conversationId: 42 })).toBe(true);

      expect(micBeforePickUp).toBe(false);
      expect(track.enabled).toBe(true);
      expect(state.active.phase).toBe('in_call');
    });

    it('shows "Chamando…" until Meta answers and can be cancelled', async () => {
      let replyDial;
      WhatsappVoiceCallsAPI.dial.mockReturnValue(
        new Promise(resolve => {
          replyDial = resolve;
        })
      );
      WhatsappVoiceCallsAPI.terminate.mockResolvedValue({ data: {} });

      const { dial, hangUp, state } = useWhatsappVoiceCall();
      const pending = dial({ conversationId: 42 });
      await vi.waitFor(() =>
        expect(WhatsappVoiceCallsAPI.dial).toHaveBeenCalled()
      );
      expect(state.active.phase).toBe('dialing');

      await hangUp();
      expect(state.active).toBeNull();
      replyDial({ data: outboundCall() });

      expect(await pending).toBe(false);
      expect(WhatsappVoiceCallsAPI.terminate).toHaveBeenCalledTimes(1);
      expect(WhatsappVoiceCallsAPI.terminate).toHaveBeenCalledWith(9);
    });

    it('explains a missing call permission', async () => {
      WhatsappVoiceCallsAPI.dial.mockRejectedValue({
        response: {
          status: 422,
          data: { error: 'No permission', code: 138006 },
        },
      });

      const { dial, state } = useWhatsappVoiceCall();
      expect(await dial({ conversationId: 42 })).toBe(false);

      expect(state.error).toBe('NO_PERMISSION');
      expect(state.active).toBeNull();
      expect(track.stop).toHaveBeenCalled();
    });

    it('explains the emergency pause', async () => {
      WhatsappVoiceCallsAPI.dial.mockRejectedValue({
        response: { status: 422, data: { error: 'account_paused' } },
      });

      const { dial, state } = useWhatsappVoiceCall();
      await dial({ conversationId: 42 });

      expect(state.error).toBe('PAUSED');
    });

    it('explains that the contact is in the blacklist', async () => {
      const { dial, state } = useWhatsappVoiceCall();
      WhatsappVoiceCallsAPI.dial.mockRejectedValue({
        response: { status: 422, data: { error: 'contact_blacklisted' } },
      });
      await dial({ conversationId: 42 });
      expect(state.error).toBe('BLACKLISTED');
    });

    it('explains that the number is tied to another calling system (SIP)', async () => {
      const { dial, state, clearError } = useWhatsappVoiceCall();
      WhatsappVoiceCallsAPI.dial.mockRejectedValue({
        response: { status: 422, data: { error: 'sip_active' } },
      });
      await dial({ conversationId: 42 });
      expect(state.error).toBe('SIP_ACTIVE');

      // Meta took the call but nothing ever happened.
      clearError();
      WhatsappVoiceCallsAPI.dial.mockResolvedValue({ data: outboundCall() });
      WhatsappVoiceCallsAPI.show.mockResolvedValue({
        data: outboundCall({ status: 'missed', problem: 'sip_active' }),
      });
      await dial({ conversationId: 42 });
      expect(state.error).toBe('SIP_ACTIVE');
    });

    it('tells the agent the customer declined', async () => {
      WhatsappVoiceCallsAPI.dial.mockResolvedValue({ data: outboundCall() });
      WhatsappVoiceCallsAPI.show.mockResolvedValue({
        data: outboundCall({ status: 'rejected' }),
      });

      const { dial, state } = useWhatsappVoiceCall();
      await dial({ conversationId: 42 });

      expect(state.error).toBe('DECLINED');
      expect(state.active).toBeNull();
    });

    it('ends quietly when the customer hangs up during the call', async () => {
      WhatsappVoiceCallsAPI.dial.mockResolvedValue({ data: outboundCall() });
      WhatsappVoiceCallsAPI.show.mockResolvedValue({
        data: outboundCall({ status: 'in_progress', sdp_answer: 'v=0 meta' }),
      });

      const { dial, onUpdated, state } = useWhatsappVoiceCall();
      await dial({ conversationId: 42 });
      onUpdated(outboundCall({ status: 'completed', duration_seconds: 40 }));

      expect(state.active).toBeNull();
      expect(state.error).toBe('');
    });

    it('never rings for a call made by an agent', () => {
      const { onRinging, ringingCalls } = useWhatsappVoiceCall();
      onRinging(ringingCall({ direction: 'outbound' }));
      expect(ringingCalls.value).toHaveLength(0);
    });
  });
});
