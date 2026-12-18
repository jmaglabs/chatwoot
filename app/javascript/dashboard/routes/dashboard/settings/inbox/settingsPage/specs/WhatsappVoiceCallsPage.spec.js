import { ref } from 'vue';
import { mount, flushPromises, config } from '@vue/test-utils';
import FloatingVue from 'floating-vue';
import { createI18n } from 'vue-i18n';
import WhatsappVoiceCallsPage from '../WhatsappVoiceCallsPage.vue';
import WhatsappVoiceCallsAPI from 'dashboard/api/whatsappVoiceCalls';

const { alert, isAdmin, offModules, openDialog, closeDialog } = vi.hoisted(
  () => ({
    alert: vi.fn(),
    isAdmin: { value: true },
    offModules: { value: [] },
    openDialog: vi.fn(),
    closeDialog: vi.fn(),
  })
);

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: ref(isAdmin.value) }),
}));
vi.mock('dashboard/composables/useAccountModules', () => ({
  useAccountModules: () => ({
    isModuleOn: flag => !offModules.value.includes(flag),
  }),
}));
vi.mock('vuex', () => ({
  useStore: () => ({ dispatch: vi.fn(() => Promise.resolve()) }),
}));
vi.mock('dashboard/api/whatsappVoiceCalls', () => ({
  default: {
    getSettings: vi.fn(),
    updateSettings: vi.fn(),
    getMetaStatus: vi.fn(),
    setMetaCalling: vi.fn(),
  },
}));

const settings = (overrides = {}) => ({
  enabled: true,
  outbound_enabled: false,
  embedded_signup: false,
  phone_number: '+552133902305',
  webhook_url: 'https://chat.example.com/webhooks/whatsapp',
  last_calls_event_at: null,
  ...overrides,
});

const DialogStub = {
  name: 'Dialog',
  props: ['title', 'description', 'confirmButtonLabel', 'type', 'isLoading'],
  emits: ['confirm'],
  template: '<div data-test-id="confirm-dialog">{{ title }}</div>',
  methods: { open: openDialog, close: closeDialog },
};

const mountPage = async () => {
  const wrapper = mount(WhatsappVoiceCallsPage, {
    props: { inbox: { id: 6 } },
    global: {
      stubs: { Spinner: true, Switch: true, Dialog: DialogStub },
    },
  });
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);

describe('WhatsappVoiceCallsPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    isAdmin.value = true;
    offModules.value = [];
    WhatsappVoiceCallsAPI.getSettings.mockResolvedValue({ data: settings() });
    WhatsappVoiceCallsAPI.getMetaStatus.mockResolvedValue({
      data: { status: 'ENABLED', error: null },
    });
  });

  it('no longer shows the webhook URL and points to the Configuration tab', async () => {
    const wrapper = await mountPage();

    expect(wrapper.text()).not.toContain(
      'https://chat.example.com/webhooks/whatsapp'
    );
    expect(wrapper.text()).not.toContain('POST /<PHONE_NUMBER_ID>');
    await byTestId(wrapper, 'whatsapp-calls-open-configuration').trigger(
      'click'
    );
    expect(wrapper.emitted('goToConfiguration')).toHaveLength(1);
  });

  it('says when no calls event arrived yet, and when the last one did', async () => {
    let wrapper = await mountPage();
    expect(byTestId(wrapper, 'whatsapp-calls-last-event').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.STEPS.WEBHOOK.NO_EVENT'
    );

    WhatsappVoiceCallsAPI.getSettings.mockResolvedValue({
      data: settings({ last_calls_event_at: '2026-12-17T18:00:00Z' }),
    });
    wrapper = await mountPage();
    expect(byTestId(wrapper, 'whatsapp-calls-last-event').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.STEPS.WEBHOOK.LAST_EVENT'
    );
  });

  it('formats the last calls event date in Chatwoot locales like pt_BR', async () => {
    WhatsappVoiceCallsAPI.getSettings.mockResolvedValue({
      data: settings({ last_calls_event_at: '2026-12-17T18:00:00Z' }),
    });
    const plugins = config.global.plugins;
    config.global.plugins = [
      createI18n({ legacy: false, locale: 'pt_BR', messages: {} }),
      FloatingVue,
    ];
    let wrapper;
    try {
      wrapper = await mountPage();
    } finally {
      config.global.plugins = plugins;
    }
    expect(byTestId(wrapper, 'whatsapp-calls-meta-card').exists()).toBe(true);
    expect(byTestId(wrapper, 'whatsapp-calls-last-event').exists()).toBe(true);
  });

  it('reads the calling status of the number at Meta', async () => {
    const wrapper = await mountPage();

    expect(WhatsappVoiceCallsAPI.getMetaStatus).toHaveBeenCalledWith(6);
    expect(byTestId(wrapper, 'whatsapp-calls-meta-status').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.META.ENABLED'
    );
    expect(byTestId(wrapper, 'whatsapp-calls-meta-disable').exists()).toBe(
      true
    );
    expect(byTestId(wrapper, 'whatsapp-calls-meta-enable').exists()).toBe(
      false
    );
    expect(byTestId(wrapper, 'whatsapp-outbound-calls-warning').exists()).toBe(
      false
    );
  });

  it('turns calling on after confirmation and shows the new status', async () => {
    WhatsappVoiceCallsAPI.getMetaStatus.mockResolvedValue({
      data: { status: 'DISABLED', error: null },
    });
    WhatsappVoiceCallsAPI.setMetaCalling.mockResolvedValue({
      data: { status: 'ENABLED', error: null },
    });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'whatsapp-outbound-calls-warning').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.NEEDS_META'
    );
    expect(byTestId(wrapper, 'whatsapp-calls-needs-meta').exists()).toBe(true);

    await byTestId(wrapper, 'whatsapp-calls-meta-enable').trigger('click');
    expect(openDialog).toHaveBeenCalled();
    expect(WhatsappVoiceCallsAPI.setMetaCalling).not.toHaveBeenCalled();

    wrapper.findComponent(DialogStub).vm.$emit('confirm');
    await flushPromises();

    expect(WhatsappVoiceCallsAPI.setMetaCalling).toHaveBeenCalledWith(6, true);
    expect(byTestId(wrapper, 'whatsapp-calls-meta-status').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.META.ENABLED'
    );
    expect(alert).toHaveBeenCalledWith(
      'WHATSAPP_VOICE_CALL.SETTINGS.META.ENABLED_OK'
    );
  });

  it('turns calling off after confirmation', async () => {
    WhatsappVoiceCallsAPI.setMetaCalling.mockResolvedValue({
      data: { status: 'DISABLED', error: null },
    });
    const wrapper = await mountPage();

    await byTestId(wrapper, 'whatsapp-calls-meta-disable').trigger('click');
    wrapper.findComponent(DialogStub).vm.$emit('confirm');
    await flushPromises();

    expect(WhatsappVoiceCallsAPI.setMetaCalling).toHaveBeenCalledWith(6, false);
    expect(byTestId(wrapper, 'whatsapp-calls-meta-status').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.META.DISABLED'
    );
  });

  it('explains an expired token and links to the Configuration tab', async () => {
    WhatsappVoiceCallsAPI.getMetaStatus.mockResolvedValue({
      data: {
        status: 'ERROR',
        error: { code: '190', message: 'Session has expired' },
      },
    });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'whatsapp-calls-meta-status').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.META.UNKNOWN'
    );
    expect(byTestId(wrapper, 'whatsapp-calls-meta-error').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.META.ERRORS.EXPIRED'
    );
    expect(byTestId(wrapper, 'whatsapp-calls-meta-enable').exists()).toBe(
      false
    );
    await byTestId(wrapper, 'whatsapp-calls-meta-configuration').trigger(
      'click'
    );
    expect(wrapper.emitted('goToConfiguration')).toHaveLength(1);
  });

  it('shows Meta own message for other errors', async () => {
    WhatsappVoiceCallsAPI.getMetaStatus.mockResolvedValue({
      data: { status: 'ERROR', error: { code: '100', message: 'Bad number' } },
    });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'whatsapp-calls-meta-error').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.META.ERRORS.GENERIC'
    );
    expect(
      byTestId(wrapper, 'whatsapp-calls-meta-configuration').exists()
    ).toBe(false);
  });

  it('checks the status again on "Verificar de novo"', async () => {
    const wrapper = await mountPage();
    WhatsappVoiceCallsAPI.getMetaStatus.mockResolvedValue({
      data: { status: 'DISABLED', error: null },
    });

    await byTestId(wrapper, 'whatsapp-calls-meta-recheck').trigger('click');
    await flushPromises();

    expect(WhatsappVoiceCallsAPI.getMetaStatus).toHaveBeenCalledTimes(2);
    expect(byTestId(wrapper, 'whatsapp-calls-meta-status').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.META.DISABLED'
    );
  });

  it('does not let agents turn calling on or off', async () => {
    isAdmin.value = false;
    WhatsappVoiceCallsAPI.getMetaStatus.mockResolvedValue({
      data: { status: 'DISABLED', error: null },
    });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'whatsapp-calls-meta-enable').exists()).toBe(
      false
    );
    expect(byTestId(wrapper, 'whatsapp-calls-meta-admin-only').exists()).toBe(
      true
    );
  });

  it('locks "Fazer ligações" with a notice while the account resource is off', async () => {
    offModules.value = ['whatsapp_outbound_calls'];
    WhatsappVoiceCallsAPI.getSettings.mockResolvedValue({
      data: settings({ outbound_enabled: true }),
    });
    const wrapper = await mountPage();
    const outbound = wrapper.findComponent(
      '[data-test-id="whatsapp-outbound-calls-switch"]'
    );

    expect(byTestId(wrapper, 'whatsapp-outbound-calls-warning').text()).toBe(
      'WHATSAPP_VOICE_CALL.SETTINGS.OUTBOUND.RESOURCE_OFF'
    );
    expect(outbound.props('modelValue')).toBe(false);
    expect(outbound.props('disabled')).toBe(true);
    const inbound = wrapper.findComponent(
      '[data-test-id="whatsapp-calls-switch"]'
    );
    expect(inbound.props('modelValue')).toBe(true);
    expect(inbound.props('disabled')).toBe(false);
  });

  it('keeps "Fazer ligações" usable while the account resource is on', async () => {
    const wrapper = await mountPage();
    const outbound = wrapper.findComponent(
      '[data-test-id="whatsapp-outbound-calls-switch"]'
    );

    expect(outbound.props('disabled')).toBe(false);
    expect(byTestId(wrapper, 'whatsapp-outbound-calls-warning').exists()).toBe(
      false
    );
  });
});
