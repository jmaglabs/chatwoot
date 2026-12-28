import { flushPromises } from '@vue/test-utils';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import {
  useTwilioVoiceCall,
  useTwilioVoiceOrigins,
  blockedReasonCode,
  resetTwilioVoiceCallState,
} from '../useTwilioVoiceCall';

vi.mock('dashboard/api/twilioVoiceCalls', () => ({
  default: {
    ringing: vi.fn(),
    origins: vi.fn(),
    token: vi.fn(),
    dial: vi.fn(),
    accept: vi.fn(),
    hangup: vi.fn(),
    transfer: vi.fn(),
    declineTransfer: vi.fn(),
  },
}));

// Twilio Voice SDK stand-in: no network, no real call.
const fakeEmitter = () => {
  const handlers = {};
  return {
    handlers,
    on: (event, handler) => {
      handlers[event] = handler;
    },
    emit: (event, ...args) => handlers[event]?.(...args),
  };
};

const FakeCall = { last: null };
const createFakeCall = params => {
  const call = {
    params,
    ...fakeEmitter(),
    mute: vi.fn(),
    sendDigits: vi.fn(),
  };
  call.disconnect = vi.fn(() => call.emit('disconnect'));
  FakeCall.last = call;
  return call;
};

const FakeDevice = { instances: [] };
const createFakeDevice = (token, options) => {
  const device = {
    token,
    options,
    ...fakeEmitter(),
    destroy: vi.fn(),
    updateToken: vi.fn(),
    connect: ({ params }) => Promise.resolve(createFakeCall(params)),
  };
  FakeDevice.instances.push(device);
  return device;
};

vi.mock('@twilio/voice-sdk', () => ({
  Device: function Device(...args) {
    return createFakeDevice(...args);
  },
}));

const ringingCall = (overrides = {}) => ({
  id: 7,
  inbox_id: 3,
  inbox_name: 'Comercial',
  conversation_id: 42,
  status: 'ringing',
  direction: 'inbound',
  from_number: '+5511999990000',
  contact: { name: 'Maria Cliente', phone_number: '+5511999990000' },
  created_at: Math.floor(Date.now() / 1000),
  ...overrides,
});

describe('useTwilioVoiceCall', () => {
  let track;

  beforeEach(() => {
    resetTwilioVoiceCallState();
    vi.clearAllMocks();
    FakeDevice.instances = [];
    track = { stop: vi.fn() };
    Object.defineProperty(global.navigator, 'mediaDevices', {
      configurable: true,
      value: {
        getUserMedia: vi.fn().mockResolvedValue({ getTracks: () => [track] }),
      },
    });
    TwilioVoiceCallsAPI.hangup.mockResolvedValue({ data: {} });
    TwilioVoiceCallsAPI.declineTransfer.mockResolvedValue({ data: {} });
  });

  afterEach(() => resetTwilioVoiceCallState());

  describe('received calls', () => {
    it('rings only for inbound ringing calls', () => {
      const { state, onRinging, ringingCalls } = useTwilioVoiceCall();

      onRinging(ringingCall({ id: 8, direction: 'outbound' }));
      onRinging(ringingCall({ id: 9, status: 'completed' }));
      expect(state.incoming).toHaveLength(0);

      onRinging(ringingCall());
      expect(ringingCalls.value.map(call => call.id)).toEqual([7]);
    });

    it('drops a popup that is too old', () => {
      const { onRinging, ringingCalls } = useTwilioVoiceCall();
      onRinging(
        ringingCall({ created_at: Math.floor(Date.now() / 1000) - 120 })
      );
      expect(ringingCalls.value).toHaveLength(0);
    });

    it('answers: microphone, accept, then joins with the call id', async () => {
      TwilioVoiceCallsAPI.accept.mockResolvedValue({
        data: { ...ringingCall(), status: 'accepting', token: 'tok-1' },
      });
      const { state, onRinging, answer } = useTwilioVoiceCall();
      onRinging(ringingCall());

      expect(await answer(ringingCall())).toBe(true);
      expect(navigator.mediaDevices.getUserMedia).toHaveBeenCalledWith({
        audio: true,
      });
      expect(track.stop).toHaveBeenCalled();
      expect(TwilioVoiceCallsAPI.accept).toHaveBeenCalledWith(7);
      expect(FakeDevice.instances[0].token).toBe('tok-1');
      expect(FakeCall.last.params).toEqual({ CallId: '7' });
      expect(state.incoming).toHaveLength(0);
      expect(state.active.phase).toBe('connecting');

      FakeCall.last.emit('accept');
      expect(state.active.phase).toBe('in_call');
      expect(state.active.startedAt).toBeTruthy();
    });

    it('tells the agent when another one answered first', async () => {
      TwilioVoiceCallsAPI.accept.mockRejectedValue({
        response: { status: 409 },
      });
      const { state, answer } = useTwilioVoiceCall();

      expect(await answer(ringingCall())).toBe(false);
      expect(state.error).toBe('TAKEN');
      expect(state.active).toBeNull();
      expect(FakeDevice.instances).toHaveLength(0);
    });

    it('does not accept the call when the microphone is blocked', async () => {
      navigator.mediaDevices.getUserMedia.mockRejectedValue({
        name: 'NotAllowedError',
      });
      const { state, answer } = useTwilioVoiceCall();

      expect(await answer(ringingCall())).toBe(false);
      expect(state.error).toBe('MIC_BLOCKED');
      expect(TwilioVoiceCallsAPI.accept).not.toHaveBeenCalled();
    });

    it('hides a call taken by someone else and ends the active one', async () => {
      TwilioVoiceCallsAPI.accept.mockResolvedValue({
        data: { ...ringingCall(), status: 'accepting', token: 'tok-1' },
      });
      const { state, onRinging, onUpdated, answer, dismiss } =
        useTwilioVoiceCall();
      onRinging(ringingCall({ id: 8 }));
      onUpdated(ringingCall({ id: 8, status: 'accepting' }));
      expect(state.incoming).toHaveLength(0);

      onRinging(ringingCall({ id: 9 }));
      dismiss(ringingCall({ id: 9 }));
      expect(state.incoming).toHaveLength(0);

      await answer(ringingCall());
      onUpdated(ringingCall({ status: 'in_progress' }));
      expect(state.active.phase).toBe('in_call');
      onUpdated(ringingCall({ status: 'completed' }));
      expect(state.active).toBeNull();
      expect(FakeDevice.instances[0].destroy).toHaveBeenCalled();
    });

    it('restores calls still ringing after a reload', async () => {
      TwilioVoiceCallsAPI.ringing.mockResolvedValue({
        data: { payload: [ringingCall()] },
      });
      const { state, restoreRinging } = useTwilioVoiceCall();
      await restoreRinging();
      expect(state.incoming.map(call => call.id)).toEqual([7]);
    });

    it('restores received and transferred calls together', async () => {
      const transfer = { state: 'ringing', returned: true };
      TwilioVoiceCallsAPI.ringing.mockResolvedValue({
        data: {
          payload: [
            ringingCall(),
            ringingCall({ id: 8, status: 'in_progress', transfer }),
          ],
        },
      });
      const { state, restoreRinging } = useTwilioVoiceCall();
      await restoreRinging();
      expect(state.incoming.map(call => call.id)).toEqual([7, 8]);
    });

    it('does not ring an ignored call again on a reconnection, unless it is transferred', async () => {
      const { state, onRinging, dismiss, restoreRinging } =
        useTwilioVoiceCall();
      onRinging(ringingCall());
      dismiss(ringingCall());

      TwilioVoiceCallsAPI.ringing.mockResolvedValue({
        data: { payload: [ringingCall(), ringingCall({ id: 8 })] },
      });
      await restoreRinging();
      expect(state.incoming.map(call => call.id)).toEqual([8]);

      const transfer = { state: 'ringing' };
      TwilioVoiceCallsAPI.ringing.mockResolvedValue({
        data: { payload: [ringingCall({ status: 'in_progress', transfer })] },
      });
      await restoreRinging();
      expect(state.incoming.map(call => call.id)).toEqual([8, 7]);
    });
  });

  describe('two agents with Chatwoot open', () => {
    // The call state lives in the module: a fresh import is another browser.
    const openScreen = async () => {
      vi.resetModules();
      const screen = await import('../useTwilioVoiceCall');
      return screen.useTwilioVoiceCall();
    };
    let first;
    let second;

    beforeEach(async () => {
      let taken = false;
      first = await openScreen();
      second = await openScreen();
      // Like the server: the first to accept wins and the next one gets 409.
      TwilioVoiceCallsAPI.accept.mockImplementation(() => {
        if (taken) {
          return Promise.reject(
            Object.assign(new Error('taken'), { response: { status: 409 } })
          );
        }
        taken = true;
        return Promise.resolve({
          data: ringingCall({ status: 'accepting', token: 'tok-1' }),
        });
      });
      [first, second].forEach(screen => screen.onRinging(ringingCall()));
    });

    it('rings on both and stops on the other one when the first answers', async () => {
      expect(first.ringingCalls.value).toHaveLength(1);
      expect(second.ringingCalls.value).toHaveLength(1);

      expect(await first.answer(ringingCall())).toBe(true);
      const taken = ringingCall({ status: 'accepting', agent_id: 1 });
      first.onUpdated(taken, { agentId: 1 });
      second.onUpdated(taken, { agentId: 2 });
      FakeCall.last.emit('accept');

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
      expect(second.state.active).toBeNull();
      expect(second.state.error).toBe('TAKEN');
      expect(second.ringingCalls.value).toHaveLength(0);
      expect(FakeDevice.instances).toHaveLength(1);
      expect(TwilioVoiceCallsAPI.hangup).not.toHaveBeenCalled();
    });

    it('keeps ringing for the other one when an agent ignores it', () => {
      first.dismiss(ringingCall());

      expect(first.ringingCalls.value).toHaveLength(0);
      expect(second.ringingCalls.value).toHaveLength(1);
    });
  });

  describe('calls made by the agent', () => {
    const created = {
      id: 11,
      inbox_id: 3,
      status: 'dialing',
      direction: 'outbound',
      to_number: '+5511988887777',
      token: 'tok-2',
    };

    it('creates the call, then connects with its id only', async () => {
      TwilioVoiceCallsAPI.dial.mockResolvedValue({ data: created });
      const { state, dial } = useTwilioVoiceCall();

      expect(
        await dial({ inboxId: 3, conversationId: 42, inboxName: 'Comercial' })
      ).toBe(true);
      expect(TwilioVoiceCallsAPI.dial).toHaveBeenCalledWith({
        inboxId: 3,
        conversationId: 42,
        to: null,
      });
      expect(FakeDevice.instances[0].token).toBe('tok-2');
      expect(FakeCall.last.params).toEqual({ CallId: '11' });
      expect(state.active.phase).toBe('dialing');
      expect(state.active.call.id).toBe(11);

      FakeCall.last.emit('accept');
      expect(state.active.phase).toBe('in_call');
    });

    it('maps the server reason when the call is blocked', async () => {
      TwilioVoiceCallsAPI.dial.mockRejectedValue({
        response: { status: 422, data: { error: 'outside_hours' } },
      });
      const { state, dial } = useTwilioVoiceCall();

      expect(await dial({ inboxId: 3, conversationId: 42 })).toBe(false);
      expect(state.error).toBe('OUTSIDE_HOURS');
      expect(state.active).toBeNull();
      expect(TwilioVoiceCallsAPI.hangup).not.toHaveBeenCalled();

      // The widget clears the notice; the Discador still knows why, until the
      // next call.
      state.error = '';
      expect(state.dialError).toBe('OUTSIDE_HOURS');
      TwilioVoiceCallsAPI.dial.mockResolvedValue({ data: created });
      await dial({ inboxId: 3, conversationId: 42 });
      expect(state.dialError).toBe('');
    });

    it('reports no answer when the customer never picks up', async () => {
      TwilioVoiceCallsAPI.dial.mockResolvedValue({ data: created });
      const { state, dial, onUpdated } = useTwilioVoiceCall();
      await dial({ inboxId: 3, conversationId: 42 });

      onUpdated({ ...created, status: 'missed' });
      expect(state.error).toBe('NO_ANSWER');
      expect(state.active).toBeNull();
    });

    it('hangs up at the server and in the browser', async () => {
      TwilioVoiceCallsAPI.dial.mockResolvedValue({ data: created });
      const { state, dial, hangUp, toggleMute } = useTwilioVoiceCall();
      await dial({ inboxId: 3, conversationId: 42 });
      const call = FakeCall.last;

      toggleMute();
      expect(call.mute).toHaveBeenCalledWith(true);
      expect(state.active.muted).toBe(true);

      await hangUp();
      expect(call.disconnect).toHaveBeenCalled();
      expect(TwilioVoiceCallsAPI.hangup).toHaveBeenCalledWith(11);
      expect(state.active).toBeNull();
      expect(state.error).toBe('');
    });

    it('sends keypad digits only once the call is connected', async () => {
      TwilioVoiceCallsAPI.dial.mockResolvedValue({ data: created });
      const { state, dial, sendDigit } = useTwilioVoiceCall();
      await dial({ inboxId: 3, conversationId: 42 });
      const call = FakeCall.last;

      expect(sendDigit('1')).toBe(false);
      expect(call.sendDigits).not.toHaveBeenCalled();

      call.emit('accept');
      expect(sendDigit('1')).toBe(true);
      expect(sendDigit('#')).toBe(true);
      expect(sendDigit('x')).toBe(false);
      expect(sendDigit('12')).toBe(false);
      expect(call.sendDigits.mock.calls).toEqual([['1'], ['#']]);
      expect(state.active.digits).toBe('1#');
    });

    it('hangs up a call the agent cancelled while it was being created', async () => {
      let resolveDial;
      TwilioVoiceCallsAPI.dial.mockReturnValue(
        new Promise(resolve => {
          resolveDial = resolve;
        })
      );
      const { state, dial, hangUp } = useTwilioVoiceCall();
      const pending = dial({ inboxId: 3, conversationId: 42 });
      await flushPromises();

      await hangUp();
      expect(state.active).toBeNull();
      resolveDial({ data: created });

      expect(await pending).toBe(false);
      expect(TwilioVoiceCallsAPI.hangup).toHaveBeenCalledWith(11);
      expect(FakeDevice.instances).toHaveLength(0);
    });

    it('tells the server when the browser loses the call before the customer answers', async () => {
      vi.useFakeTimers();
      TwilioVoiceCallsAPI.dial.mockResolvedValue({ data: created });
      const { state, dial } = useTwilioVoiceCall();
      await dial({ inboxId: 3, to: '+5511988887777' });

      FakeCall.last.emit('error', { code: 31005 });
      expect(state.active).toBeNull();
      expect(state.error).toBe('FAILED');
      // Twilio's own callbacks come first; the server ignores a call already finished.
      expect(TwilioVoiceCallsAPI.hangup).not.toHaveBeenCalled();
      vi.advanceTimersByTime(3000);
      expect(TwilioVoiceCallsAPI.hangup).toHaveBeenCalledWith(11);

      TwilioVoiceCallsAPI.hangup.mockClear();
      await dial({ inboxId: 3, to: '+5511988887777' });
      FakeCall.last.emit('disconnect');
      vi.advanceTimersByTime(3000);
      expect(TwilioVoiceCallsAPI.hangup).toHaveBeenCalledWith(11);
      vi.useRealTimers();
    });

    it('does not end at the server a call that was answered, hung up here or already finished', async () => {
      vi.useFakeTimers();
      TwilioVoiceCallsAPI.dial.mockResolvedValue({ data: created });
      const { dial, hangUp, onUpdated } = useTwilioVoiceCall();

      await dial({ inboxId: 3, to: '+5511988887777' });
      FakeCall.last.emit('accept');
      FakeCall.last.emit('disconnect');
      vi.advanceTimersByTime(5000);
      expect(TwilioVoiceCallsAPI.hangup).not.toHaveBeenCalled();

      await dial({ inboxId: 3, to: '+5511988887777' });
      const finished = FakeCall.last;
      onUpdated({ ...created, status: 'rejected' });
      finished.emit('disconnect');
      vi.advanceTimersByTime(5000);
      expect(TwilioVoiceCallsAPI.hangup).not.toHaveBeenCalled();

      await dial({ inboxId: 3, to: '+5511988887777' });
      await hangUp();
      vi.advanceTimersByTime(5000);
      expect(TwilioVoiceCallsAPI.hangup).toHaveBeenCalledTimes(1);
      vi.useRealTimers();
    });

    it('does not start a second call during one', async () => {
      TwilioVoiceCallsAPI.dial.mockResolvedValue({ data: created });
      const { dial } = useTwilioVoiceCall();
      await dial({ inboxId: 3, conversationId: 42 });

      expect(await dial({ inboxId: 3, conversationId: 43 })).toBe(false);
      expect(TwilioVoiceCallsAPI.dial).toHaveBeenCalledTimes(1);
    });
  });

  describe('transfers', () => {
    const ANA = 1;
    const BIA = 2;
    const transferred = (overrides = {}, transfer = {}) =>
      ringingCall({
        status: 'in_progress',
        agent_id: ANA,
        // The call is older than any ring time; the transfer just started.
        created_at: Math.floor(Date.now() / 1000) - 600,
        transfer: {
          state: 'ringing',
          returned: false,
          started_at: Math.floor(Date.now() / 1000),
          from_agent_id: ANA,
          to_agent_id: BIA,
          ...transfer,
        },
        ...overrides,
      });

    const startAnswered = async () => {
      TwilioVoiceCallsAPI.accept.mockResolvedValue({
        data: { ...ringingCall(), status: 'accepting', token: 'tok-1' },
      });
      const voice = useTwilioVoiceCall();
      await voice.answer(ringingCall());
      FakeCall.last.emit('accept');
      return voice;
    };

    it('passes the call on and leaves only after Twilio moved the customer', async () => {
      vi.useFakeTimers();
      TwilioVoiceCallsAPI.transfer.mockResolvedValue({ data: {} });
      const { state, transfer } = await startAnswered();
      const call = FakeCall.last;

      expect(await transfer(BIA)).toBe(true);
      expect(TwilioVoiceCallsAPI.transfer).toHaveBeenCalledWith(7, BIA);
      expect(state.active).toBeNull();
      expect(call.mute).toHaveBeenCalledWith(true);
      expect(call.disconnect).not.toHaveBeenCalled();

      vi.advanceTimersByTime(3000);
      expect(call.disconnect).toHaveBeenCalled();
      expect(TwilioVoiceCallsAPI.hangup).not.toHaveBeenCalled();
      vi.useRealTimers();
    });

    it('keeps the call and says why when the transfer is refused', async () => {
      TwilioVoiceCallsAPI.transfer.mockRejectedValue({
        response: { status: 422, data: { error: 'agent_busy' } },
      });
      const { state, transfer } = await startAnswered();

      expect(await transfer(BIA)).toBe(false);
      expect(state.error).toBe('TRANSFER_AGENT_BUSY');
      expect(state.active).toMatchObject({
        phase: 'in_call',
        transferring: false,
      });
    });

    it('is only possible during a connected call', async () => {
      const { transfer } = useTwilioVoiceCall();
      expect(await transfer(BIA)).toBe(false);
      expect(TwilioVoiceCallsAPI.transfer).not.toHaveBeenCalled();
    });

    it('rings for the chosen agent, who is in the call only after joining', async () => {
      const { state, onRinging, onUpdated, ringingCalls, answer } =
        useTwilioVoiceCall();
      onRinging(transferred());
      expect(ringingCalls.value.map(call => call.id)).toEqual([7]);

      const accepting = transferred({}, { state: 'accepting' });
      TwilioVoiceCallsAPI.accept.mockResolvedValue({
        data: { ...accepting, token: 'tok-2' },
      });
      await answer(transferred());
      onUpdated(accepting, { agentId: BIA });
      expect(state.active.phase).toBe('connecting');

      onUpdated(
        { ...transferred({ agent_id: BIA }), transfer: null },
        { agentId: BIA }
      );
      expect(state.active.phase).toBe('in_call');
    });

    it('closes the popup and the call of an agent who is no longer in charge', async () => {
      const { state, onRinging, onUpdated, answer } = useTwilioVoiceCall();
      const back = transferred(
        {},
        { returned: true, from_agent_id: BIA, to_agent_id: ANA }
      );
      onRinging(transferred());
      onUpdated(back, { agentId: BIA });
      expect(state.incoming).toHaveLength(0);

      TwilioVoiceCallsAPI.accept.mockResolvedValue({
        data: { ...transferred({}, { state: 'accepting' }), token: 'tok-2' },
      });
      await answer(transferred());
      onUpdated(back, { agentId: BIA });
      expect(state.active).toBeNull();
    });

    it('gives the call back when refused, cancelled or without microphone', async () => {
      const { onRinging, dismiss, answer, hangUp } = useTwilioVoiceCall();
      onRinging(transferred());
      dismiss(transferred());
      expect(TwilioVoiceCallsAPI.declineTransfer).toHaveBeenCalledTimes(1);

      TwilioVoiceCallsAPI.accept.mockResolvedValue({
        data: { ...transferred({}, { state: 'accepting' }), token: 'tok-2' },
      });
      await answer(transferred());
      await hangUp();
      expect(TwilioVoiceCallsAPI.declineTransfer).toHaveBeenCalledTimes(2);
      expect(TwilioVoiceCallsAPI.hangup).not.toHaveBeenCalled();

      navigator.mediaDevices.getUserMedia.mockRejectedValue({
        name: 'NotAllowedError',
      });
      await answer(transferred());
      dismiss(ringingCall());
      expect(
        TwilioVoiceCallsAPI.declineTransfer.mock.calls.map(
          ([, options]) => options.unable
        )
      ).toEqual([false, false, true]);
    });
  });

  describe('origins', () => {
    it('loads the voice inboxes once and only when calls are available', async () => {
      TwilioVoiceCallsAPI.origins.mockResolvedValue({
        data: {
          available: true,
          payload: [{ id: 3, name: 'Comercial', phone_number: '+5511' }],
        },
      });
      const { origins, loadOrigins } = useTwilioVoiceOrigins();
      await loadOrigins();
      await loadOrigins();
      expect(origins.value.map(origin => origin.id)).toEqual([3]);
      expect(TwilioVoiceCallsAPI.origins).toHaveBeenCalledTimes(1);

      TwilioVoiceCallsAPI.origins.mockResolvedValue({
        data: { available: false, payload: [{ id: 3 }] },
      });
      await loadOrigins({ force: true });
      expect(origins.value).toEqual([]);
    });
  });

  it('maps every server reason', () => {
    [
      'not_inbox_member',
      'unavailable',
      'invalid_number',
      'own_number',
      'contact_blocked',
      'contact_blacklisted',
      'account_paused',
      'outside_hours',
      'call_in_progress',
    ].forEach(reason => expect(blockedReasonCode(reason)).not.toBe(''));
    expect(blockedReasonCode('other')).toBe('');
  });
});
