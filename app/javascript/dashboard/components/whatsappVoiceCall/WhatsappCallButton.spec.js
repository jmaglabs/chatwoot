import { mount, flushPromises } from '@vue/test-utils';
import { reactive } from 'vue';
import WhatsappCallButton from './WhatsappCallButton.vue';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';

const mockState = reactive({ active: null });
const mockDial = vi.fn();

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
    locale: { value: 'pt-BR' },
  }),
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('dashboard/api/whatsappVoiceCalls', () => ({
  default: { outboundStatus: vi.fn(), requestPermission: vi.fn() },
}));

vi.mock('dashboard/composables/useWhatsappVoiceCall', () => ({
  useWhatsappVoiceCall: () => ({ state: mockState, dial: mockDial }),
}));

// The real dialog uses <dialog>.showModal(); keep its slots and buttons.
const DialogStub = {
  props: ['title', 'disableConfirmButton', 'confirmButtonLabel'],
  emits: ['confirm'],
  methods: { open() {}, close() {} },
  template: `<div><slot /><button data-test-id="confirm" :disabled="disableConfirmButton" @click="$emit('confirm')">{{ confirmButtonLabel }}</button></div>`,
};

const inbox = {
  id: 3,
  name: 'WhatsApp Oficial',
  whatsapp_outbound_calls: true,
};
const contact = { id: 5, name: 'Maria Cliente' };

const baseStatus = (overrides = {}) => ({
  blocked_reason: null,
  messaging_window_open: true,
  request: null,
  live_call: null,
  permission: { status: 'no_permission', expires_at: null },
  can_start_call: false,
  can_request_permission: true,
  ...overrides,
});

const mountButton = (props = {}) =>
  mount(WhatsappCallButton, {
    props: { conversationId: 42, inbox, contact, ...props },
    global: { stubs: { Dialog: DialogStub }, directives: { tooltip: {} } },
  });

const openPanel = async wrapper => {
  await wrapper.find('[data-test-id="whatsapp-call-button"]').trigger('click');
  await flushPromises();
};

describe('WhatsappCallButton', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mockState.active = null;
  });

  it('only shows up when outbound calls are on for the inbox', () => {
    const wrapper = mountButton({
      inbox: { ...inbox, whatsapp_outbound_calls: false },
    });
    expect(wrapper.find('[data-test-id="whatsapp-call-button"]').exists()).toBe(
      false
    );
  });

  it('drops the label in compact mode but keeps the accessible name', () => {
    const full = mountButton().find('[data-test-id="whatsapp-call-button"]');
    expect(full.attributes('label')).toBe(
      'WHATSAPP_VOICE_CALL.OUTBOUND.BUTTON'
    );
    const compact = mountButton({ compact: true }).find(
      '[data-test-id="whatsapp-call-button"]'
    );
    expect(compact.attributes('label')).toBe('');
    expect(compact.attributes('aria-label')).toBe(
      'WHATSAPP_VOICE_CALL.OUTBOUND.BUTTON'
    );
  });

  it('asks for permission when the customer has not allowed calls', async () => {
    WhatsappVoiceCallsAPI.outboundStatus.mockResolvedValue({
      data: baseStatus(),
    });
    WhatsappVoiceCallsAPI.requestPermission.mockResolvedValue({
      data: {
        message_id: 1,
        status: baseStatus({
          request: { state: 'pending', requested_at: 1767000000 },
        }),
      },
    });
    const wrapper = mountButton();
    await openPanel(wrapper);

    expect(WhatsappVoiceCallsAPI.outboundStatus).toHaveBeenCalledWith(42);
    expect(
      wrapper.find('[data-test-id="whatsapp-call-permission"]').text()
    ).toBe('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.NONE');
    expect(
      wrapper.find('[data-test-id="confirm"]').attributes('disabled')
    ).toBeDefined();

    await wrapper
      .find('[data-test-id="whatsapp-call-request"]')
      .trigger('click');
    await flushPromises();

    expect(WhatsappVoiceCallsAPI.requestPermission).toHaveBeenCalledWith(
      42,
      'WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.DEFAULT_TEXT'
    );
    expect(
      wrapper.find('[data-test-id="whatsapp-call-permission"]').text()
    ).toContain('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.REQUESTED');
  });

  it('calls when the customer allowed it', async () => {
    WhatsappVoiceCallsAPI.outboundStatus.mockResolvedValue({
      data: baseStatus({
        permission: { status: 'temporary', expires_at: 1767225600 },
        can_start_call: true,
      }),
    });
    const wrapper = mountButton();
    await openPanel(wrapper);

    expect(
      wrapper.find('[data-test-id="whatsapp-call-permission"]').text()
    ).toContain('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.TEMPORARY');
    await wrapper.find('[data-test-id="confirm"]').trigger('click');

    expect(mockDial).toHaveBeenCalledWith({
      conversationId: 42,
      contact,
      inboxName: 'WhatsApp Oficial',
    });
  });

  it('explains why the agent cannot call', async () => {
    WhatsappVoiceCallsAPI.outboundStatus.mockResolvedValue({
      data: baseStatus({ blocked_reason: 'account_paused', permission: null }),
    });
    const wrapper = mountButton();
    await openPanel(wrapper);

    expect(wrapper.find('[data-test-id="whatsapp-call-blocked"]').text()).toBe(
      'WHATSAPP_VOICE_CALL.OUTBOUND.BLOCKED.account_paused'
    );
    expect(
      wrapper.find('[data-test-id="whatsapp-call-request"]').exists()
    ).toBe(false);
  });

  it('explains a 403 for agents outside the inbox without an error toast', async () => {
    WhatsappVoiceCallsAPI.outboundStatus.mockRejectedValue({
      response: { status: 403, data: { error: 'not_inbox_member' } },
    });
    const wrapper = mountButton();
    await openPanel(wrapper);

    expect(wrapper.find('[data-test-id="whatsapp-call-blocked"]').text()).toBe(
      'WHATSAPP_VOICE_CALL.OUTBOUND.BLOCKED.not_inbox_member'
    );
  });
});
