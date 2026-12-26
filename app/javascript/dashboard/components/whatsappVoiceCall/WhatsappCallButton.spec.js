import { mount, flushPromises } from '@vue/test-utils';
import { reactive } from 'vue';
import WhatsappCallButton from './WhatsappCallButton.vue';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';
import { useAlert } from 'dashboard/composables';
import ptBR from 'dashboard/i18n/locale/pt_BR/whatsappVoiceCall.json';
import en from 'dashboard/i18n/locale/en/whatsappVoiceCall.json';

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

const RouterLinkStub = {
  props: ['to'],
  emits: ['click'],
  template: `<a :data-route="to.name" :data-query="JSON.stringify(to.query)" @click="$emit('click')"><slot /></a>`,
};

const mountButton = (props = {}, stubs = { Dialog: DialogStub }) =>
  mount(WhatsappCallButton, {
    props: { conversationId: 42, inbox, contact, ...props },
    global: {
      stubs: { RouterLink: RouterLinkStub, ...stubs },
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

  describe('answers of Meta (simulated)', () => {
    const template = {
      name: 'pedido_ligacao',
      language: 'pt_BR',
      category: 'utility',
      body: 'Oi {{1}}, podemos ligar pelo WhatsApp?',
      variables: ['1'],
    };
    const closed = (overrides = {}) =>
      baseStatus({ messaging_window_open: false, ...overrides });
    const find = (wrapper, id) =>
      wrapper.find(`[data-test-id="whatsapp-call-${id}"]`);

    const load = async data => {
      WhatsappVoiceCallsAPI.outboundStatus.mockResolvedValue({ data });
      const wrapper = mountButton();
      await openPanel(wrapper);
      return wrapper;
    };

    it.each([
      ['permanent', { status: 'permanent', expires_at: null }, 'PERMANENT'],
      [
        'temporary',
        { status: 'temporary', expires_at: 1767225600 },
        'TEMPORARY',
      ],
    ])(
      'lets the agent call with a %s permission and the 24 hours closed',
      async (_, permission, key) => {
        const wrapper = await load(
          closed({
            permission: {
              ...permission,
              source: 'meta',
              checked_at: 1767000000,
            },
            can_start_call: true,
          })
        );

        expect(find(wrapper, 'permission').text()).toContain(
          `WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.${key}`
        );
        expect(find(wrapper, 'permission-source').text()).toContain(
          'WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.SOURCE_META'
        );
        expect(
          wrapper.find('[data-test-id="confirm"]').attributes('disabled')
        ).toBeUndefined();
        await wrapper.find('[data-test-id="confirm"]').trigger('click');
        expect(mockDial).toHaveBeenCalled();
      }
    );

    it('does not offer a new request when the permission is permanent', async () => {
      const wrapper = await load(
        closed({
          permission: { status: 'permanent', source: 'meta' },
          can_start_call: true,
          templates: [template],
        })
      );
      expect(find(wrapper, 'request-section').exists()).toBe(false);
    });

    it('says when the answer came from the history because Meta did not answer', async () => {
      const wrapper = await load(
        closed({
          permission: {
            status: 'temporary',
            expires_at: 1767225600,
            source: 'history',
          },
          can_start_call: true,
          meta_error: 'Sem conexão com a Meta',
        })
      );
      expect(find(wrapper, 'permission-source').text()).toBe(
        'WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.SOURCE_HISTORY'
      );
      expect(find(wrapper, 'meta-error').text()).toContain(
        'Sem conexão com a Meta'
      );
    });

    it('warns when the history says yes and Meta says there is no permission', async () => {
      const wrapper = await load(
        closed({
          permission: { status: 'no_permission', source: 'meta' },
          history_permission: { status: 'temporary', expires_at: 1767225600 },
          templates: [template],
        })
      );
      expect(find(wrapper, 'history').text()).toContain(
        'WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.HISTORY_TEMPORARY'
      );
      expect(
        wrapper.find('[data-test-id="confirm"]').attributes('disabled')
      ).toBeDefined();
    });

    it('shows the Meta refusal and blocks the call', async () => {
      const wrapper = await load(
        closed({
          permission: null,
          can_start_call: false,
          can_request_permission: false,
          meta_error: 'As ligações não estão ativas neste número.',
          meta_error_code: 138000,
        })
      );
      expect(find(wrapper, 'meta-error').text()).toContain(
        'As ligações não estão ativas neste número.'
      );
      expect(
        wrapper.find('[data-test-id="confirm"]').attributes('disabled')
      ).toBeDefined();
      expect(find(wrapper, 'request-hint').exists()).toBe(false);
    });

    it('asks with an approved template when the 24 hours are closed', async () => {
      WhatsappVoiceCallsAPI.requestPermission.mockResolvedValue({
        data: {
          message_id: 9,
          status: closed({
            templates: [template],
            request: { state: 'pending', requested_at: 1767000000 },
          }),
        },
      });
      const wrapper = await load(closed({ templates: [template] }));

      const select = find(wrapper, 'request-mode');
      expect(
        select.findAll('option').map(option => option.element.value)
      ).toEqual(['pedido_ligacao|pt_BR']);
      expect(find(wrapper, 'request-hint').text()).toBe(
        'WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.WINDOW_CLOSED_TEMPLATE'
      );
      expect(find(wrapper, 'request').attributes('disabled')).toBeDefined();

      await find(wrapper, 'variable-1').setValue('Maria');
      expect(find(wrapper, 'template-preview').text()).toBe(
        'Oi Maria, podemos ligar pelo WhatsApp?'
      );
      await find(wrapper, 'request').trigger('click');
      await flushPromises();

      expect(WhatsappVoiceCallsAPI.requestPermission).toHaveBeenCalledWith(
        42,
        '',
        {
          template: { name: 'pedido_ligacao', language: 'pt_BR' },
          variables: { 1: 'Maria' },
        }
      );
      expect(useAlert).toHaveBeenCalledWith(
        'WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.SENT'
      );
    });

    it('lets the agent pick free text or a template inside the 24 hours', async () => {
      const wrapper = await load(baseStatus({ templates: [template] }));
      const select = find(wrapper, 'request-mode');
      expect(select.element.value).toBe('free_text');
      expect(select.findAll('option')).toHaveLength(2);

      await select.setValue('pedido_ligacao|pt_BR');
      expect(find(wrapper, 'template-preview').exists()).toBe(true);
    });

    it.each([
      [true, 'templates-link'],
      [false, null],
    ])(
      'explains how to create a template when there is none (admin: %s)',
      async (admin, link) => {
        const wrapper = await load(
          closed({ templates: [], can_manage_templates: admin })
        );
        expect(find(wrapper, 'no-template').text()).toContain(
          'WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.NO_TEMPLATE_TEXT'
        );
        expect(find(wrapper, 'request').exists()).toBe(false);
        expect(find(wrapper, 'templates-link').exists()).toBe(!!link);
        if (link) {
          expect(find(wrapper, link).attributes('data-route')).toBe(
            'settings_templates_new'
          );
          expect(
            JSON.parse(find(wrapper, link).attributes('data-query'))
          ).toMatchObject({ call_permission: 1 });
        } else {
          expect(find(wrapper, 'no-template').text()).toContain(
            'WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.ASK_ADMIN'
          );
        }
      }
    );

    it('shows the request limits and when the agent can ask again', async () => {
      const wrapper = await load(
        closed({
          templates: [template],
          can_request_permission: false,
          request_limits: [
            { period: 'day', used: 1, max: 1, resets_at: 1767086400 },
            { period: 'week', used: 1, max: 2, resets_at: null },
          ],
        })
      );
      expect(find(wrapper, 'request-limits').text()).toBe(
        'WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.LIMITS {"day":1,"dayMax":1,"week":1,"weekMax":2}'
      );
      expect(find(wrapper, 'request-hint').text()).toContain(
        'WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.LIMIT_REACHED_UNTIL'
      );
      await find(wrapper, 'variable-1').setValue('Maria');
      expect(find(wrapper, 'request').attributes('disabled')).toBeDefined();
    });

    it('shows why the last request was not delivered', async () => {
      const wrapper = await load(
        closed({
          templates: [template],
          request: { state: 'failed', error: 'Modelo pausado pela Meta' },
        })
      );
      expect(find(wrapper, 'permission').text()).toContain(
        'WHATSAPP_VOICE_CALL.OUTBOUND.PERMISSION.REQUEST_FAILED_REASON'
      );
      expect(find(wrapper, 'permission').text()).toContain(
        'Modelo pausado pela Meta'
      );
    });

    it('explains a refused request in plain words', async () => {
      WhatsappVoiceCallsAPI.requestPermission.mockRejectedValue({
        response: { status: 422, data: { error: 'template_not_found' } },
      });
      const wrapper = await load(closed({ templates: [template] }));
      await find(wrapper, 'variable-1').setValue('Maria');
      await find(wrapper, 'request').trigger('click');
      await flushPromises();
      expect(useAlert).toHaveBeenCalledWith(
        'WHATSAPP_VOICE_CALL.OUTBOUND.BLOCKED.template_not_found'
      );
    });
  });
});

// The notice must say that a single approved template is enough.
describe('WhatsappCallButton missing template notice', () => {
  it('says one template is enough, in pt-BR and en', () => {
    const pt = ptBR.WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST;
    const english = en.WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST;

    expect(pt.NO_TEMPLATE_TITLE).toBe(
      'Basta um modelo aprovado para pedir permissão'
    );
    expect(pt.NO_TEMPLATE_TEXT).toContain('Basta um modelo');
    expect(pt.NO_TEMPLATE_TITLE).not.toContain('Falta');
    expect(english.NO_TEMPLATE_TITLE).toBe(
      'One approved template is enough to ask for permission'
    );
    expect(english.NO_TEMPLATE_TEXT).toContain('One template is enough');
  });

  it('asks to take a pending conversation before asking for permission', async () => {
    WhatsappVoiceCallsAPI.outboundStatus.mockResolvedValue({
      data: baseStatus(),
    });
    const button = wrapper =>
      wrapper.find('[data-test-id="whatsapp-call-request"]');
    const free = mountButton();
    await openPanel(free);
    expect(button(free).attributes('disabled')).toBeUndefined();

    const wrapper = mountButton({ mustTake: true });
    await openPanel(wrapper);
    expect(button(wrapper).attributes('disabled')).toBeDefined();
    expect(
      wrapper.find('[data-test-id="whatsapp-call-request-hint"]').text()
    ).toBe('WHATSAPP_VOICE_CALL.OUTBOUND.REQUEST.MUST_TAKE');
  });
});
