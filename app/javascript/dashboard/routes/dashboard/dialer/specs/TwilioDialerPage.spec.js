import { flushPromises, mount } from '@vue/test-utils';
import { computed, reactive, ref } from 'vue';
import { emitter } from 'shared/helpers/mitt';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';
import { unavailableRouteModule } from 'dashboard/helper/accountModules';
import { routes } from '../dialer.routes';
import TwilioDialerPage from '../TwilioDialerPage.vue';

// No real call: the API and the call composable are fakes.
vi.mock('dashboard/api/twilioVoiceCalls', () => ({
  default: {
    preflight: vi.fn(),
    recent: vi.fn(),
    recording: vi.fn(),
  },
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
    locale: ref('pt_BR'),
  }),
}));

vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => computed(() => 1),
}));

vi.mock('@chatwoot/utils', async importOriginal => ({
  ...(await importOriginal()),
  // Runs the preflight at once instead of after the typing pause.
  debounce: fn => fn,
}));

const mockState = reactive({ active: null });
const mockDial = vi.fn();
const mockOrigins = ref([]);
const mockLoadOrigins = vi.fn();

vi.mock('dashboard/composables/useTwilioVoiceCall', async importOriginal => {
  const actual = await importOriginal();
  return {
    ...actual,
    useTwilioVoiceCall: () => ({ state: mockState, dial: mockDial }),
    useTwilioVoiceOrigins: () => ({
      origins: mockOrigins,
      loadOrigins: mockLoadOrigins,
    }),
  };
});

const ORIGINS = [
  { id: 3, name: 'Comercial', phone_number: '+5511900000001' },
  { id: 4, name: 'Suporte', phone_number: '+5511900000002' },
];

const historyCall = (overrides = {}) => ({
  id: 21,
  inbox_id: 3,
  inbox_name: 'Comercial',
  direction: 'outbound',
  status: 'completed',
  to_number: '+5511988887777',
  from_number: '+5511900000001',
  duration_seconds: 135,
  conversation_id: 42,
  agent_name: 'Ana',
  has_recording: true,
  contact: { name: 'Maria Cliente', phone_number: '+5511988887777' },
  created_at: 1766030400,
  ...overrides,
});

const mountPage = async () => {
  const wrapper = mount(TwilioDialerPage, {
    global: {
      stubs: {
        CrmPageLayout: { template: '<div><slot /></div>' },
        'router-link': { template: '<a><slot /></a>' },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);

const typeNumber = async (wrapper, value) => {
  await find(wrapper, 'twilio-dialer-number').setValue(value);
  await flushPromises();
};

describe('TwilioDialerPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mockState.active = null;
    mockOrigins.value = ORIGINS;
    mockLoadOrigins.mockResolvedValue();
    TwilioVoiceCallsAPI.recent.mockResolvedValue({
      data: { payload: [historyCall()] },
    });
    TwilioVoiceCallsAPI.preflight.mockResolvedValue({
      data: { blocked_reason: null, number: '+5511977776666', live_call: null },
    });
    global.URL.createObjectURL = vi.fn(() => 'blob:recording');
    global.URL.revokeObjectURL = vi.fn();
  });

  it('tells agents without a voice inbox that they cannot call', async () => {
    mockOrigins.value = [];
    const wrapper = await mountPage();
    expect(find(wrapper, 'twilio-dialer-empty').exists()).toBe(true);
    expect(find(wrapper, 'twilio-dialer-call').exists()).toBe(false);
  });

  it('types with the keypad, checks the number and calls from the chosen inbox', async () => {
    const wrapper = await mountPage();
    const callButton = find(wrapper, 'twilio-dialer-call');
    expect(callButton.attributes('disabled')).toBeDefined();

    await find(wrapper, 'twilio-dialer-plus').trigger('click');
    // Number typed with letters and spaces keeps only + and digits.
    await typeNumber(wrapper, '+55 (11) 97777-6666');
    expect(find(wrapper, 'twilio-dialer-number').element.value).toBe(
      '+5511977776666'
    );
    await find(wrapper, 'twilio-dialpad-1').trigger('click');
    await find(wrapper, 'twilio-dialer-backspace').trigger('click');
    await flushPromises();

    expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
      inboxId: 3,
      to: '+5511977776666',
    });
    expect(find(wrapper, 'twilio-dialpad-*').attributes('disabled')).toBe('');

    await find(wrapper, 'twilio-dialer-origin').setValue(4);
    await flushPromises();
    expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
      inboxId: 4,
      to: '+5511977776666',
    });

    await find(wrapper, 'twilio-dialer-call').trigger('click');
    expect(mockDial).toHaveBeenCalledWith({
      inboxId: 4,
      to: '+5511977776666',
      inboxName: 'Suporte',
    });
  });

  it('shows why the server blocks the number and does not call', async () => {
    TwilioVoiceCallsAPI.preflight.mockResolvedValue({
      data: { blocked_reason: 'outside_hours', number: '+5511977776666' },
    });
    const wrapper = await mountPage();
    await typeNumber(wrapper, '+5511977776666');

    expect(find(wrapper, 'twilio-dialer-blocked').text()).toBe(
      'TWILIO_VOICE_CALL.OUTBOUND.BLOCKED.outside_hours'
    );
    await find(wrapper, 'twilio-dialer-call').trigger('click');
    expect(mockDial).not.toHaveBeenCalled();
  });

  it('does not check short numbers or call while another call is live', async () => {
    const wrapper = await mountPage();
    await typeNumber(wrapper, '1234');
    expect(TwilioVoiceCallsAPI.preflight).not.toHaveBeenCalled();

    mockState.active = { phase: 'in_call' };
    await typeNumber(wrapper, '+5511977776666');
    expect(find(wrapper, 'twilio-dialer-busy').exists()).toBe(true);
    await find(wrapper, 'twilio-dialer-call').trigger('click');
    expect(mockDial).not.toHaveBeenCalled();
  });

  it('lists the latest calls and fills the dialer to call again', async () => {
    const wrapper = await mountPage();
    const rows = wrapper.findAll('[data-test-id="twilio-dialer-call-row"]');
    expect(rows).toHaveLength(1);
    expect(rows[0].text()).toContain('Maria Cliente');
    expect(rows[0].text()).toContain('2:15');
    expect(rows[0].text()).toContain(
      'TWILIO_VOICE_CALL.DIALER.STATUS.COMPLETED'
    );

    await find(wrapper, 'twilio-dialer-call-back').trigger('click');
    expect(find(wrapper, 'twilio-dialer-number').element.value).toBe(
      '+5511988887777'
    );
  });

  it('adds and updates calls that arrive in real time', async () => {
    const wrapper = await mountPage();
    emitter.emit(
      'twilio_voice_call.updated',
      historyCall({ id: 22, status: 'missed', contact: null })
    );
    emitter.emit(
      'twilio_voice_call.updated',
      historyCall({ id: 21, status: 'failed' })
    );
    await flushPromises();

    const rows = wrapper.findAll('[data-test-id="twilio-dialer-call-row"]');
    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('+5511988887777');
    expect(rows[0].text()).toContain('TWILIO_VOICE_CALL.DIALER.STATUS.MISSED');
    expect(rows[1].text()).toContain('TWILIO_VOICE_CALL.DIALER.STATUS.FAILED');
    wrapper.unmount();
  });

  it('plays the recording from a file fetched with the agent session', async () => {
    TwilioVoiceCallsAPI.recording.mockResolvedValue({
      data: new Blob(['mp3']),
    });
    const wrapper = await mountPage();

    await find(wrapper, 'twilio-dialer-play').trigger('click');
    await flushPromises();

    expect(TwilioVoiceCallsAPI.recording).toHaveBeenCalledWith(21, 0);
    expect(find(wrapper, 'twilio-dialer-audio').attributes('src')).toBe(
      'blob:recording'
    );
    wrapper.unmount();
    expect(URL.revokeObjectURL).toHaveBeenCalledWith('blob:recording');
  });

  it('plays every part of a transferred call', async () => {
    URL.createObjectURL
      .mockReturnValueOnce('blob:ana')
      .mockReturnValueOnce('blob:bia');
    TwilioVoiceCallsAPI.recent.mockResolvedValue({
      data: { payload: [historyCall({ recordings_count: 2 })] },
    });
    TwilioVoiceCallsAPI.recording.mockResolvedValue({
      data: new Blob(['mp3']),
    });
    const wrapper = await mountPage();
    await find(wrapper, 'twilio-dialer-play').trigger('click');
    await flushPromises();

    const players = wrapper.findAll('[data-test-id="twilio-dialer-audio"]');
    expect(players.map(player => player.attributes('src'))).toEqual([
      'blob:ana',
      'blob:bia',
    ]);
    expect(players[1].attributes('autoplay')).toBeUndefined();
  });

  it('says so when the recording cannot be loaded', async () => {
    TwilioVoiceCallsAPI.recording.mockRejectedValue(new Error('502'));
    const wrapper = await mountPage();
    await find(wrapper, 'twilio-dialer-play').trigger('click');
    await flushPromises();
    expect(wrapper.text()).toContain(
      'TWILIO_VOICE_CALL.DIALER.RECORDING_ERROR'
    );
  });
});

describe('Discador route', () => {
  const moduleFor = features =>
    unavailableRouteModule({ id: 1, features }, routes);

  it('belongs to the Twilio resource of the account', () => {
    expect(moduleFor({ channel_twilio: true })).toBeNull();
    expect(moduleFor({ channel_twilio: false })).toBe('channel_twilio');
  });

  it('does not depend on the WhatsApp call resources', () => {
    expect(
      moduleFor({
        channel_twilio: true,
        whatsapp_calls: false,
        whatsapp_outbound_calls: false,
      })
    ).toBeNull();
  });
});
