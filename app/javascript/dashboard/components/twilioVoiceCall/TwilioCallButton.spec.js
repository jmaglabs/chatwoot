import { mount, flushPromises } from '@vue/test-utils';
import { reactive, ref } from 'vue';
import TwilioCallButton from './TwilioCallButton.vue';
import TwilioVoiceCallsAPI from 'dashboard/api/twilioVoiceCalls';

const mockState = reactive({ active: null });
const mockDial = vi.fn();
const mockOrigins = ref([]);
const mockLoadOrigins = vi.fn();

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
  }),
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('dashboard/api/twilioVoiceCalls', () => ({
  default: { preflight: vi.fn() },
}));

vi.mock('dashboard/composables/useTwilioVoiceCall', () => ({
  useTwilioVoiceCall: () => ({ state: mockState, dial: mockDial }),
  useTwilioVoiceOrigins: () => ({
    origins: mockOrigins,
    loadOrigins: mockLoadOrigins,
  }),
}));

// The real dialog uses <dialog>.showModal(); keep its slots and buttons.
const DialogStub = {
  props: ['title', 'disableConfirmButton', 'confirmButtonLabel'],
  emits: ['confirm'],
  methods: { open() {}, close() {} },
  template: `<div><slot /><button data-test-id="confirm" :disabled="disableConfirmButton" @click="$emit('confirm')">{{ confirmButtonLabel }}</button></div>`,
};

const voiceInbox = {
  id: 3,
  name: 'Comercial',
  channel_type: 'Channel::TwilioVoice',
};
const whatsappInbox = {
  id: 9,
  name: 'WhatsApp',
  channel_type: 'Channel::Whatsapp',
};
const contact = {
  id: 5,
  name: 'Maria Cliente',
  phone_number: '+5511988887777',
};

const mountButton = (props = {}) =>
  mount(TwilioCallButton, {
    props: { conversationId: 42, inbox: voiceInbox, contact, ...props },
    global: {
      stubs: { Dialog: DialogStub },
      directives: { tooltip: {} },
    },
  });

const openPanel = async wrapper => {
  await wrapper.find('[data-test-id="twilio-call-button"]').trigger('click');
  await flushPromises();
};

describe('TwilioCallButton', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mockState.active = null;
    mockOrigins.value = [
      { id: 3, name: 'Comercial', phone_number: '+5511333330000' },
      { id: 4, name: 'Suporte', phone_number: '+5511444440000' },
    ];
    TwilioVoiceCallsAPI.preflight.mockResolvedValue({
      data: { blocked_reason: null, number: '+5511988887777', live_call: null },
    });
  });

  it('is hidden when the agent has no voice inbox', () => {
    mockOrigins.value = [];
    const wrapper = mountButton();
    expect(mockLoadOrigins).toHaveBeenCalled();
    expect(wrapper.find('[data-test-id="twilio-call-button"]').exists()).toBe(
      false
    );
  });

  it('is hidden in other inboxes when the contact has no phone', () => {
    const wrapper = mountButton({
      inbox: whatsappInbox,
      contact: { id: 5, name: 'Sem telefone' },
    });
    expect(wrapper.find('[data-test-id="twilio-call-button"]').exists()).toBe(
      false
    );
  });

  it('shows "Ligar" in a voice inbox and only the icon in compact mode', () => {
    const selector = '[data-test-id="twilio-call-button"]';
    expect(mountButton().find(selector).attributes('label')).toBe(
      'TWILIO_VOICE_CALL.OUTBOUND.BUTTON'
    );
    const compact = mountButton({ compact: true }).find(selector);
    expect(compact.attributes('label')).toBe('');
    expect(compact.attributes('aria-label')).toBe(
      'TWILIO_VOICE_CALL.OUTBOUND.TOOLTIP'
    );
  });

  it('checks the call from the conversation inbox and dials', async () => {
    const wrapper = mountButton();
    await openPanel(wrapper);

    expect(TwilioVoiceCallsAPI.preflight).toHaveBeenCalledWith({
      inboxId: 3,
      conversationId: 42,
    });
    expect(
      wrapper.find('[data-test-id="twilio-call-number"]').text()
    ).toContain('+5511988887777');

    await wrapper.find('[data-test-id="confirm"]').trigger('click');
    expect(mockDial).toHaveBeenCalledWith({
      inboxId: 3,
      conversationId: 42,
      contact,
      inboxName: 'Comercial',
    });
  });

  it('lets the agent pick the origin number', async () => {
    const wrapper = mountButton({ inbox: whatsappInbox });
    await openPanel(wrapper);
    expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
      inboxId: 3,
      conversationId: 42,
    });

    await wrapper.find('[data-test-id="twilio-call-origin"]').setValue('4');
    await flushPromises();
    expect(TwilioVoiceCallsAPI.preflight).toHaveBeenLastCalledWith({
      inboxId: 4,
      conversationId: 42,
    });

    await wrapper.find('[data-test-id="confirm"]').trigger('click');
    expect(mockDial).toHaveBeenCalledWith(
      expect.objectContaining({ inboxId: 4, inboxName: 'Suporte' })
    );
  });

  it('shows why the call is blocked and keeps "Ligar agora" off', async () => {
    TwilioVoiceCallsAPI.preflight.mockResolvedValue({
      data: { blocked_reason: 'outside_hours', number: '+5511988887777' },
    });
    const wrapper = mountButton();
    await openPanel(wrapper);

    expect(wrapper.find('[data-test-id="twilio-call-blocked"]').text()).toBe(
      'TWILIO_VOICE_CALL.OUTBOUND.BLOCKED.outside_hours'
    );
    expect(
      wrapper.find('[data-test-id="confirm"]').attributes('disabled')
    ).toBeDefined();
    await wrapper.find('[data-test-id="confirm"]').trigger('click');
    expect(mockDial).not.toHaveBeenCalled();
  });

  it('blocks a second call while one is live', async () => {
    TwilioVoiceCallsAPI.preflight.mockResolvedValue({
      data: {
        blocked_reason: null,
        number: '+5511988887777',
        live_call: { id: 99 },
      },
    });
    const wrapper = mountButton();
    await openPanel(wrapper);

    expect(wrapper.text()).toContain(
      'TWILIO_VOICE_CALL.OUTBOUND.CALL_IN_PROGRESS'
    );
    expect(
      wrapper.find('[data-test-id="confirm"]').attributes('disabled')
    ).toBeDefined();
  });
});
