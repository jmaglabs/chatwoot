import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { computed, reactive, ref } from 'vue';
import TwilioVoiceCallWidget from './TwilioVoiceCallWidget.vue';
import { useAlert } from 'dashboard/composables';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';

const mockAvailability = ref('online');
const mockState = reactive({ active: null, error: '' });
const mockRinging = ref([]);
const mockApi = {
  answer: vi.fn(),
  dismiss: vi.fn(),
  hangUp: vi.fn(),
  toggleMute: vi.fn(),
  sendDigit: vi.fn(),
  transfer: vi.fn(),
  onRinging: vi.fn(),
  onUpdated: vi.fn(),
  restoreRinging: vi.fn(),
  clearError: vi.fn(),
};

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
  }),
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: getter =>
    computed(() =>
      getter === 'getCurrentUserAvailability' ? mockAvailability.value : 1
    ),
}));

vi.mock('dashboard/composables/useTwilioVoiceCall', async importOriginal => {
  const actual = await importOriginal();
  return {
    ...actual,
    useTwilioVoiceCall: () => ({
      state: mockState,
      ringingCalls: computed(() => mockRinging.value),
      elapsedSeconds: computed(() => 75),
      ...mockApi,
    }),
  };
});

const call = {
  id: 7,
  inbox_name: 'Comercial',
  conversation_id: 42,
  direction: 'inbound',
  from_number: '+5511999990000',
  contact: { name: 'Maria Cliente', phone_number: '+5511999990000' },
};

const mountWidget = () =>
  mount(TwilioVoiceCallWidget, {
    global: {
      stubs: {
        Avatar: true,
        TwilioTransferPanel: {
          name: 'TwilioTransferPanel',
          props: ['callId', 'disabled'],
          emits: ['select', 'loaded'],
          template: '<div data-test-id="twilio-transfer-panel" />',
        },
        'router-link': {
          name: 'RouterLinkStub',
          props: ['to'],
          template: '<a><slot /></a>',
        },
      },
    },
  });

// Each widget listens to the shared emitter until it is unmounted.
enableAutoUnmount(afterEach);

describe('TwilioVoiceCallWidget', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mockAvailability.value = 'online';
    mockState.active = null;
    mockState.error = '';
    mockRinging.value = [];
  });

  it('stays hidden when nothing is ringing', () => {
    const wrapper = mountWidget();
    expect(wrapper.find('[role="dialog"]').exists()).toBe(false);
  });

  it('shows caller, number and inbox, and answers or dismisses', async () => {
    mockRinging.value = [call, { ...call, id: 8 }];
    const wrapper = mountWidget();

    expect(wrapper.find('[data-test-id="twilio-call-caller"]').text()).toBe(
      'Maria Cliente'
    );
    expect(wrapper.text()).toContain('+5511999990000');
    expect(wrapper.text()).toContain('Comercial');
    expect(wrapper.text()).toContain('TWILIO_VOICE_CALL.MORE_WAITING');

    await wrapper.find('[data-test-id="twilio-call-answer"]').trigger('click');
    expect(mockApi.answer).toHaveBeenCalledWith(call);

    await wrapper.find('[data-test-id="twilio-call-dismiss"]').trigger('click');
    expect(mockApi.dismiss).toHaveBeenCalledWith(call);
  });

  it('shows the hidden caller name without repeating a number', () => {
    mockRinging.value = [
      {
        ...call,
        from_number: 'anonymous',
        contact: { name: 'Número oculto', phone_number: null },
      },
    ];
    const wrapper = mountWidget();
    expect(wrapper.find('[data-test-id="twilio-call-caller"]').text()).toBe(
      'Número oculto'
    );
  });

  it.each(['online', 'busy', 'offline'])(
    'rings for an agent who is %s, also after a page reload',
    availability => {
      mockAvailability.value = availability;
      mountWidget();
      expect(mockApi.restoreRinging).toHaveBeenCalledTimes(1);
      expect(mockApi.restoreRinging.mock.calls[0]).toEqual([]);

      emitter.emit('twilio_voice_call.ringing', call);
      expect(mockApi.onRinging.mock.calls).toEqual([[call]]);
    }
  );

  it('looks for ringing calls again when the connection comes back', () => {
    const wrapper = mountWidget();
    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT);
    expect(mockApi.restoreRinging).toHaveBeenCalledTimes(2);

    wrapper.unmount();
    emitter.emit(BUS_EVENTS.WEBSOCKET_RECONNECT);
    expect(mockApi.restoreRinging).toHaveBeenCalledTimes(2);
  });

  it('shows no other call while the agent is on one', () => {
    mockState.active = { call, phase: 'in_call', muted: false };
    mockRinging.value = [{ ...call, id: 8 }];
    const wrapper = mountWidget();
    expect(wrapper.find('[data-test-id="twilio-call-answer"]').exists()).toBe(
      false
    );
  });

  it('shows the in-call bar with timer, mute and end', async () => {
    mockState.active = { call, phase: 'in_call', muted: false };
    const wrapper = mountWidget();

    expect(wrapper.find('[data-test-id="twilio-call-timer"]').text()).toBe(
      '1:15'
    );
    expect(wrapper.find('[data-test-id="twilio-call-answer"]').exists()).toBe(
      false
    );

    await wrapper.find('[data-test-id="twilio-call-mute"]').trigger('click');
    expect(mockApi.toggleMute).toHaveBeenCalled();

    await wrapper.find('[data-test-id="twilio-call-end"]').trigger('click');
    expect(mockApi.hangUp).toHaveBeenCalled();
  });

  it('links the call bar to the window of the call, never to its conversation', () => {
    mockState.active = { call, phase: 'in_call', muted: false };
    const wrapper = mountWidget();

    const link = wrapper.find('[data-test-id="twilio-call-details"]');
    expect(link.text()).toBe('TWILIO_VOICE_CALL.OPEN_DETAILS');
    expect(
      wrapper.findComponent({ name: 'RouterLinkStub' }).props('to')
    ).toEqual({
      name: 'call_log',
      params: { accountId: 1 },
      query: { call: '7' },
    });
    expect(wrapper.text()).not.toContain('TWILIO_VOICE_CALL.OPEN_CONVERSATION');
  });

  it('opens the keypad during a call and sends the keys pressed', async () => {
    mockState.active = { call, phase: 'in_call', muted: false, digits: '12' };
    const wrapper = mountWidget();
    const toggle = '[data-test-id="twilio-call-keypad-toggle"]';

    expect(wrapper.find('[data-test-id="twilio-dialpad"]').exists()).toBe(
      false
    );
    await wrapper.find(toggle).trigger('click');
    expect(wrapper.find('[data-test-id="twilio-call-digits"]').text()).toBe(
      '12'
    );
    await wrapper.find('[data-test-id="twilio-dialpad-5"]').trigger('click');
    await wrapper.find('[data-test-id="twilio-dialpad-#"]').trigger('click');
    expect(mockApi.sendDigit.mock.calls).toEqual([['5'], ['#']]);

    await wrapper.find(toggle).trigger('click');
    expect(wrapper.find('[data-test-id="twilio-dialpad"]').exists()).toBe(
      false
    );
  });

  it('transfers to the chosen agent, with one panel open at a time', async () => {
    mockState.active = { call, phase: 'in_call', muted: false };
    mockApi.transfer.mockResolvedValueOnce(true).mockResolvedValueOnce(false);
    const wrapper = mountWidget();

    await wrapper
      .find('[data-test-id="twilio-call-keypad-toggle"]')
      .trigger('click');
    await wrapper
      .find('[data-test-id="twilio-call-transfer-toggle"]')
      .trigger('click');
    expect(wrapper.find('[data-test-id="twilio-dialpad"]').exists()).toBe(
      false
    );

    const panel = wrapper.findComponent({ name: 'TwilioTransferPanel' });
    expect(panel.props('callId')).toBe(7);
    panel.vm.$emit('select', { id: 2, name: 'Bia' });
    await flushPromises();
    expect(mockApi.transfer).toHaveBeenCalledWith(2);
    expect(useAlert).toHaveBeenCalledTimes(1);
    expect(useAlert).toHaveBeenCalledWith(
      'TWILIO_VOICE_CALL.TRANSFER.DONE {"name":"Bia"}'
    );

    panel.vm.$emit('select', { id: 2, name: 'Bia' });
    await flushPromises();
    expect(useAlert).toHaveBeenCalledTimes(1);
  });

  it('says who transferred the call, or that it came back', () => {
    const texts = (returned, declined = false) => {
      mockRinging.value = [
        { ...call, transfer: { returned, declined, from_agent_name: 'Ana' } },
      ];
      const wrapper = mountWidget();
      return [
        wrapper.find('[data-test-id="twilio-call-incoming-title"]').text(),
        wrapper
          .find('[data-test-id="twilio-call-dismiss"]')
          .attributes('label'),
      ];
    };

    expect(texts(false)).toEqual([
      'TWILIO_VOICE_CALL.TRANSFER.INCOMING {"name":"Ana"}',
      'TWILIO_VOICE_CALL.TRANSFER.DECLINE',
    ]);
    expect(texts(true)).toEqual([
      'TWILIO_VOICE_CALL.TRANSFER.RETURNED {"name":"Ana"}',
      'TWILIO_VOICE_CALL.END',
    ]);
    expect(texts(true, true)[0]).toBe(
      'TWILIO_VOICE_CALL.TRANSFER.RETURNED_DECLINED {"name":"Ana"}'
    );
  });

  it('tells the composable which agent this browser belongs to', () => {
    const wrapper = mountWidget();
    emitter.emit('twilio_voice_call.updated', call);
    expect(mockApi.onUpdated).toHaveBeenCalledWith(call, { agentId: 1 });
    wrapper.unmount();
  });

  it('has no keypad before the call is connected', () => {
    mockState.active = {
      call: { ...call, direction: 'outbound' },
      phase: 'dialing',
      outbound: true,
      muted: false,
    };
    const wrapper = mountWidget();
    expect(
      wrapper.find('[data-test-id="twilio-call-keypad-toggle"]').exists()
    ).toBe(false);
  });

  it('shows "Chamando…" and "Cancelar" while an outbound call rings', () => {
    mockState.active = {
      call: { ...call, direction: 'outbound', to_number: '+5511988887777' },
      phase: 'dialing',
      outbound: true,
      muted: false,
    };
    const wrapper = mountWidget();

    expect(wrapper.text()).toContain('TWILIO_VOICE_CALL.OUTGOING');
    expect(wrapper.find('[data-test-id="twilio-call-timer"]').text()).toBe(
      'TWILIO_VOICE_CALL.DIALING'
    );
    expect(
      wrapper.find('[data-test-id="twilio-call-end"]').attributes('label')
    ).toBe('TWILIO_VOICE_CALL.CANCEL');
  });

  it('alerts the error and clears it', async () => {
    mountWidget();
    mockState.error = 'MIC_BLOCKED';
    await new Promise(resolve => {
      setTimeout(resolve, 0);
    });
    expect(useAlert).toHaveBeenCalledWith(
      'TWILIO_VOICE_CALL.ERRORS.MIC_BLOCKED'
    );
    expect(mockApi.clearError).toHaveBeenCalled();
  });
});
