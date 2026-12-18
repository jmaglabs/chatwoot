import { mount, flushPromises } from '@vue/test-utils';
import { reactive } from 'vue';
import WhatsappCallButton from './WhatsappCallButton.vue';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import { useAlert } from 'dashboard/composables';

const mockState = reactive({ active: null });
const mockDial = vi.fn();
const renderError = vi.fn();

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => (params ? `${key} ${JSON.stringify(params)}` : key),
    // Same format as in the app; Intl only accepts `pt-BR`.
    locale: { value: 'pt_BR' },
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

const mountButton = (props = {}, stubs = { Dialog: DialogStub }) =>
  mount(WhatsappCallButton, {
    props: { conversationId: 42, inbox, contact, ...props },
    global: {
      stubs,
      directives: { tooltip: {} },
      // Same as a production build: a render error is logged and the part is left blank.
      config: { errorHandler: renderError },
    },
  });

const permissionMessage = (id, data, status = 'sent') => ({
  id,
  status,
  content_attributes: { whatsapp_call_permission: data },
});

const openPanel = async wrapper => {
  wrapper.vm.open();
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
    expect(wrapper.vm.visible).toBe(false);
  });

  it.each([
    [{ record: true, transcribe: false }, 'RECORD'],
    [{ record: false, transcribe: true }, 'TRANSCRIBE'],
    [{ record: true, transcribe: true }, 'BOTH'],
  ])('tells the agent what is captured: %o', async (capture, key) => {
    WhatsappVoiceCallsAPI.outboundStatus.mockResolvedValue({
      data: baseStatus({ capture }),
    });
    const wrapper = mountButton();
    await openPanel(wrapper);
    expect(wrapper.find('[data-test-id="whatsapp-call-capture"]').text()).toBe(
      `WHATSAPP_VOICE_CALL.OUTBOUND.CAPTURE.${key}`
    );
  });

  it.each([
    ['both are off', { capture: { record: false, transcribe: false } }],
    ['the server does not say', {}],
    [
      'the agent cannot call',
      {
        blocked_reason: 'sip_active',
        capture: { record: true, transcribe: true },
      },
    ],
  ])('says nothing about recording when %s', async (_, overrides) => {
    WhatsappVoiceCallsAPI.outboundStatus.mockResolvedValue({
      data: baseStatus(overrides),
    });
    const wrapper = mountButton();
    await openPanel(wrapper);
    expect(
      wrapper.find('[data-test-id="whatsapp-call-capture"]').exists()
    ).toBe(false);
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

  describe('dates in the panel', () => {
    it.each([
      [
        'a request waiting for the answer',
        { request: { state: 'pending', requested_at: 1767225600 } },
      ],
      [
        'a refused request',
        { request: { state: 'rejected', responded_at: 1767225600 } },
      ],
      [
        'a temporary permission',
        { permission: { status: 'temporary', expires_at: 1767225600 } },
      ],
    ])('shows the dialog with %s', async (_, overrides) => {
      HTMLDialogElement.prototype.showModal = vi.fn();
      WhatsappVoiceCallsAPI.outboundStatus.mockResolvedValue({
        data: baseStatus(overrides),
      });
      const wrapper = mountButton(
        {},
        { TeleportWithDirection: { template: '<div><slot /></div>' } }
      );
      await openPanel(wrapper);

      const dialog = wrapper.find('dialog');
      expect(renderError).not.toHaveBeenCalled();
      expect(dialog.find('h3').text()).toBe(
        'WHATSAPP_VOICE_CALL.OUTBOUND.TITLE'
      );
      expect(dialog.find('button[type="submit"]').exists()).toBe(true);
      expect(
        dialog.find('[data-test-id="whatsapp-call-permission"]').text()
      ).toMatch(/\d{2}\/\d{2},? \d{2}:\d{2}/);
    });
  });

  describe("when the customer's answer arrives", () => {
    const request = permissionMessage(1, { type: 'request', state: 'pending' });
    const reply = permissionMessage(2, { type: 'reply', state: 'accepted' });
    const granted = baseStatus({
      permission: { status: 'permanent', expires_at: null },
      can_start_call: true,
    });

    beforeEach(() => {
      WhatsappVoiceCallsAPI.outboundStatus.mockResolvedValue({
        data: baseStatus({ request: { state: 'pending' } }),
      });
    });

    it('updates the open panel and lets the agent call', async () => {
      const wrapper = mountButton({ messages: [request] });
      await openPanel(wrapper);
      WhatsappVoiceCallsAPI.outboundStatus.mockResolvedValue({ data: granted });
      await wrapper.setProps({ messages: [request, reply] });
      await flushPromises();

      expect(
        wrapper.find('[data-test-id="whatsapp-call-permission"]').text()
      ).toBe('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.PERMANENT');
      expect(
        wrapper.find('[data-test-id="confirm"]').attributes('disabled')
      ).toBeUndefined();
    });

    it('keeps the panel as it is when the update fails', async () => {
      const wrapper = mountButton({ messages: [request] });
      await openPanel(wrapper);
      WhatsappVoiceCallsAPI.outboundStatus.mockRejectedValue(new Error('x'));
      await wrapper.setProps({ messages: [request, reply] });
      await flushPromises();

      expect(
        wrapper.find('[data-test-id="whatsapp-call-permission"]').text()
      ).toContain('WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.REQUESTED');
      expect(useAlert).not.toHaveBeenCalled();
    });

    it('asks Meta nothing with the panel closed or for other messages', async () => {
      const wrapper = mountButton({ messages: [request] });
      await wrapper.setProps({ messages: [request, reply] });
      await flushPromises();
      expect(WhatsappVoiceCallsAPI.outboundStatus).not.toHaveBeenCalled();

      await openPanel(wrapper);
      await wrapper.setProps({
        messages: [request, reply, { id: 3, content: 'Oi' }],
      });
      await flushPromises();
      expect(WhatsappVoiceCallsAPI.outboundStatus).toHaveBeenCalledTimes(1);
    });
  });
});
