import { mount } from '@vue/test-utils';
import { computed, reactive, ref } from 'vue';
import TwilioVoiceCallWidget from './TwilioVoiceCallWidget.vue';
import { useAlert } from 'dashboard/composables';

const mockAvailability = ref('online');
const mockState = reactive({ active: null, error: '' });
const mockRinging = ref([]);
const mockApi = {
  answer: vi.fn(),
  dismiss: vi.fn(),
  hangUp: vi.fn(),
  toggleMute: vi.fn(),
  sendDigit: vi.fn(),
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
      stubs: { Avatar: true, 'router-link': { template: '<a><slot /></a>' } },
    },
  });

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
    expect(mockApi.restoreRinging).toHaveBeenCalledWith({ canRing: true });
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

  it('does not ring for agents that are not online', () => {
    mockAvailability.value = 'busy';
    mountWidget();
    expect(mockApi.restoreRinging).toHaveBeenCalledWith({ canRing: false });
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
