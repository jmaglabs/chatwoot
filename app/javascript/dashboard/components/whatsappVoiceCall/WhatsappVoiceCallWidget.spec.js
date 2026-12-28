import { enableAutoUnmount, mount } from '@vue/test-utils';
import { computed, reactive, ref } from 'vue';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import { WHATSAPP_VOICE_CALL_EVENTS } from 'dashboard/composables/useWhatsappVoiceCall';
import WhatsappVoiceCallWidget from './WhatsappVoiceCallWidget.vue';

const mockAvailability = ref('online');
const mockState = reactive({ active: null, error: null });
const mockRinging = ref([]);
const mockApi = {
  answer: vi.fn(),
  reject: vi.fn(),
  hangUp: vi.fn(),
  toggleMute: vi.fn(),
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

vi.mock('dashboard/composables/useWhatsappVoiceCall', async importOriginal => {
  const actual = await importOriginal();
  return {
    ...actual,
    useWhatsappVoiceCall: () => ({
      state: mockState,
      ringingCalls: computed(() => mockRinging.value),
      elapsedSeconds: computed(() => 135),
      ...mockApi,
    }),
  };
});

const call = {
  id: 7,
  inbox_name: 'WhatsApp Oficial',
  conversation_id: 42,
  contact: { name: 'Maria Cliente', phone_number: '+5511999990000' },
};

const mountWidget = () =>
  mount(WhatsappVoiceCallWidget, {
    global: {
      stubs: { Avatar: true, 'router-link': { template: '<a><slot /></a>' } },
    },
  });

// Widgets listen to the shared emitter: one left mounted would also react in the next test.
enableAutoUnmount(afterEach);

describe('WhatsappVoiceCallWidget', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mockAvailability.value = 'online';
    mockState.active = null;
    mockState.error = null;
    mockRinging.value = [];
  });

  it('stays hidden when nothing is ringing', () => {
    const wrapper = mountWidget();
    expect(wrapper.find('[role="dialog"]').exists()).toBe(false);
    expect(mockApi.restoreRinging).toHaveBeenCalledTimes(1);
  });

  it('shows caller, number and inbox, and answers or rejects', async () => {
    mockRinging.value = [call, { ...call, id: 8 }];
    const wrapper = mountWidget();

    expect(wrapper.find('[data-test-id="whatsapp-call-caller"]').text()).toBe(
      'Maria Cliente'
    );
    expect(wrapper.text()).toContain('+5511999990000');
    expect(
      wrapper.find('[data-test-id="whatsapp-call-inbox"]').text()
    ).toContain('WhatsApp Oficial');
    expect(wrapper.text()).toContain('WHATSAPP_VOICE_CALL.MORE_WAITING');

    await wrapper
      .find('[data-test-id="whatsapp-call-answer"]')
      .trigger('click');
    expect(mockApi.answer).toHaveBeenCalledWith(call);

    await wrapper
      .find('[data-test-id="whatsapp-call-reject"]')
      .trigger('click');
    expect(mockApi.reject).toHaveBeenCalledWith(call);
  });

  it.each(['online', 'busy', 'offline'])(
    'rings for an agent who is %s, also after a page reload',
    availability => {
      mockAvailability.value = availability;
      mountWidget();
      expect(mockApi.restoreRinging).toHaveBeenCalledTimes(1);

      emitter.emit(WHATSAPP_VOICE_CALL_EVENTS.RINGING, call);
      expect(mockApi.onRinging).toHaveBeenCalledWith(call);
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

  it('shows the in-call bar with timer, mute and end', async () => {
    mockState.active = { call, phase: 'in_call', muted: false };
    const wrapper = mountWidget();

    expect(wrapper.find('[data-test-id="whatsapp-call-timer"]').text()).toBe(
      '2:15'
    );
    expect(wrapper.find('[data-test-id="whatsapp-call-answer"]').exists()).toBe(
      false
    );

    await wrapper.find('[data-test-id="whatsapp-call-mute"]').trigger('click');
    expect(mockApi.toggleMute).toHaveBeenCalled();

    await wrapper.find('[data-test-id="whatsapp-call-end"]').trigger('click');
    expect(mockApi.hangUp).toHaveBeenCalled();
  });

  it('shows "connecting" until Meta confirms the call', () => {
    mockState.active = { call, phase: 'connecting', muted: false };
    const wrapper = mountWidget();
    expect(wrapper.find('[data-test-id="whatsapp-call-timer"]').text()).toBe(
      'WHATSAPP_VOICE_CALL.CONNECTING'
    );
  });

  it('shows "Chamando…" and Cancelar while an agent call is dialing', async () => {
    mockState.active = {
      call: { ...call, direction: 'outbound' },
      phase: 'dialing',
      outbound: true,
      muted: false,
    };
    const wrapper = mountWidget();

    expect(wrapper.text()).toContain('WHATSAPP_VOICE_CALL.OUTGOING');
    expect(wrapper.find('[data-test-id="whatsapp-call-timer"]').text()).toBe(
      'WHATSAPP_VOICE_CALL.DIALING'
    );
    const end = wrapper.find('[data-test-id="whatsapp-call-end"]');
    // NextButton is stubbed globally (vitest.setup.js): the label stays an attribute.
    expect(end.attributes('label')).toBe('WHATSAPP_VOICE_CALL.CANCEL');
    expect(
      wrapper.find('[data-test-id="whatsapp-call-mute"]').attributes('disabled')
    ).toBeDefined();

    await end.trigger('click');
    expect(mockApi.hangUp).toHaveBeenCalled();
  });
});
