import { mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import MetaCapiPage from '../Index.vue';
import MetaCapiAPI from 'dashboard/api/metaCapi';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/metaCapi', () => ({
  default: {
    getSettings: vi.fn(),
    updateSettings: vi.fn(),
    checkToken: vi.fn(),
    sendTestEvent: vi.fn(),
    updateInbox: vi.fn(),
    linkDataset: vi.fn(),
    getEvents: vi.fn(),
    resendEvent: vi.fn(),
  },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<h1>{{ title }}</h1>',
  },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description', 'confirmButtonLabel', 'isLoading'],
    emits: ['confirm', 'close'],
    data: () => ({ isOpen: false }),
    methods: {
      open() {
        this.isOpen = true;
      },
      close() {
        this.isOpen = false;
      },
    },
    template:
      '<div v-if="isOpen"><button class="dialog-confirm" @click="$emit(\'confirm\')">{{ confirmButtonLabel }}</button></div>',
  },
}));

const cloudInbox = (overrides = {}) => ({
  id: 3,
  name: 'Vendas',
  provider: 'whatsapp_cloud',
  waba_id: '123456789',
  unsupported_reason: null,
  dataset_id: null,
  page_id: null,
  enabled: true,
  linked_at: null,
  ...overrides,
});

const settingsData = (overrides = {}) => ({
  module_enabled: true,
  enabled: false,
  ready: false,
  graph_version: 'v27.0',
  token_configured: false,
  token_status: 'missing',
  token_error: null,
  token_checked_at: null,
  required_permissions: [
    'whatsapp_business_management',
    'whatsapp_business_manage_events',
  ],
  test_event_code: null,
  test_mode: false,
  ldu_enabled: false,
  currency: 'BRL',
  terms_version: '2026-12-18',
  terms_accepted: false,
  terms_accepted_at: null,
  terms_accepted_by: null,
  last_test: { at: null, status: null, message: null },
  events: ['LeadSubmitted', 'Purchase'],
  inboxes: [
    cloudInbox(),
    cloudInbox({
      id: 4,
      name: 'WAHA',
      provider: 'waha',
      unsupported_reason: 'waha_unsupported',
    }),
  ],
  ...overrides,
});

const configured = (overrides = {}) =>
  settingsData({
    token_configured: true,
    token_status: 'ok',
    terms_accepted: true,
    terms_accepted_at: '2026-12-18T12:00:00Z',
    terms_accepted_by: { id: 1, name: 'Ana Admin' },
    ...overrides,
  });

const mountPage = async () => {
  const wrapper = mount(MetaCapiPage, {
    global: {
      stubs: { Spinner: true, Icon: true, RouterLink: RouterLinkStub },
    },
    attachTo: document.body,
  });
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);

describe('Meta CAPI settings page', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    MetaCapiAPI.getEvents.mockResolvedValue({
      data: { payload: [], meta: { total: 0, page: 1, per_page: 25 } },
    });
  });

  it('says what is missing before sending can start', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({ data: settingsData() });
    const wrapper = await mountPage();

    const blockers = byTestId(wrapper, 'meta-blockers').text();
    expect(blockers).toContain('META_CAPI.STATUS.MISSING_TOKEN');
    expect(blockers).toContain('META_CAPI.STATUS.MISSING_TERMS');
    expect(wrapper.find('[data-testid="meta-module-off"]').exists()).toBe(
      false
    );
    wrapper.unmount();
  });

  it('warns when the Super Admin turned the module off', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({
      data: configured({ module_enabled: false }),
    });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'meta-module-off').exists()).toBe(true);
    expect(
      byTestId(wrapper, 'meta-enabled').attributes('disabled')
    ).toBeDefined();
    wrapper.unmount();
  });

  it('shows the token only as a status that takes to Integrações', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({ data: settingsData() });
    const wrapper = await mountPage();

    const row = byTestId(wrapper, 'credential-status-meta');
    expect(row.attributes('data-state')).toBe('missing');
    expect(row.findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: 'settings_integrations_credential',
      params: { group: 'ads', service: 'meta' },
    });
    expect(byTestId(wrapper, 'meta-token').text()).toContain(
      'META_CAPI.TOKEN.MOVED'
    );
    [
      'meta-token-input',
      'meta-token-form',
      'meta-token-check',
      'meta-token-replace',
      'meta-token-remove',
    ].forEach(id =>
      expect(wrapper.find(`[data-testid="${id}"]`).exists()).toBe(false)
    );
    wrapper.unmount();
  });

  it('shows a saved token as configured with only its end', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({
      data: configured({ token_hint: 'f4k3' }),
    });
    const wrapper = await mountPage();

    const row = byTestId(wrapper, 'credential-status-meta');
    expect(row.attributes('data-state')).toBe('configured');
    expect(MetaCapiAPI.updateSettings).not.toHaveBeenCalled();
    wrapper.unmount();
  });

  it('shows a token refused by Meta', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({
      data: configured({ token_status: 'invalid' }),
    });
    const wrapper = await mountPage();

    expect(
      byTestId(wrapper, 'credential-status-meta').attributes('data-state')
    ).toBe('refused');
    wrapper.unmount();
  });

  it('shows why an inbox cannot send and offers only the others for the test', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({ data: configured() });
    const wrapper = await mountPage();

    expect(byTestId(wrapper, 'meta-inbox-reason-4').text()).toBe(
      'META_CAPI.INBOXES.REASONS.waha_unsupported'
    );
    const options = byTestId(wrapper, 'meta-test-inbox')
      .findAll('option')
      .map(option => option.text());
    expect(options).toEqual(['Vendas']);
    wrapper.unmount();
  });

  it('links the dataset and shows the Meta error when it fails', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({ data: configured() });
    MetaCapiAPI.linkDataset.mockRejectedValue({
      response: { data: { message: 'Missing permission' } },
    });
    const wrapper = await mountPage();

    await byTestId(wrapper, 'meta-inbox-link-3').trigger('click');
    await flushPromises();

    expect(MetaCapiAPI.linkDataset).toHaveBeenCalledWith(3);
    expect(byTestId(wrapper, 'meta-inbox-error-3').text()).toBe(
      'Missing permission'
    );
    wrapper.unmount();
  });

  it('sends the test event and shows the answer', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({
      data: configured({ test_event_code: 'TEST123' }),
    });
    MetaCapiAPI.sendTestEvent.mockResolvedValue({
      data: configured({
        test_event_code: 'TEST123',
        last_test: { at: '2026-12-18T12:00:00Z', status: 'ok', message: '' },
        test_result: { ok: true, message: 'Evento enviado.' },
      }),
    });
    const wrapper = await mountPage();

    await byTestId(wrapper, 'meta-test-send').trigger('click');
    await flushPromises();

    expect(MetaCapiAPI.sendTestEvent).toHaveBeenCalledWith(3);
    const result = byTestId(wrapper, 'meta-test-result').text();
    expect(result).toContain('META_CAPI.TEST.OK');
    expect(result).toContain('Evento enviado.');
    wrapper.unmount();
  });

  it('accepts the terms and turns sending on', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({
      data: settingsData({ token_configured: true, token_status: 'ok' }),
    });
    MetaCapiAPI.updateSettings
      .mockResolvedValueOnce({ data: configured() })
      .mockResolvedValueOnce({
        data: configured({ enabled: true, ready: true }),
      });
    const wrapper = await mountPage();

    await byTestId(wrapper, 'meta-terms-accept').trigger('click');
    await flushPromises();
    expect(MetaCapiAPI.updateSettings).toHaveBeenCalledWith({
      accept_terms: true,
    });
    expect(byTestId(wrapper, 'meta-terms-accepted').exists()).toBe(true);

    await byTestId(wrapper, 'meta-enabled').trigger('click');
    await flushPromises();
    expect(MetaCapiAPI.updateSettings).toHaveBeenLastCalledWith({
      enabled: true,
    });
    expect(byTestId(wrapper, 'meta-ready').text()).toBe(
      'META_CAPI.STATUS.READY'
    );
    wrapper.unmount();
  });

  it('shows the open alert and the last day summary', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({
      data: configured({
        enabled: true,
        ready: true,
        summary: {
          last_sent_at: '2026-12-18T12:00:00Z',
          sent_24h: 4,
          failed_24h: 1,
          waiting: 2,
        },
        alert: {
          kind: 'send_failed',
          message: 'Invalid parameter',
          at: '2026-12-18T12:05:00Z',
        },
      }),
    });
    const wrapper = await mountPage();

    const alertBox = byTestId(wrapper, 'meta-alert').text();
    expect(alertBox).toContain('META_CAPI.STATUS.ALERTS.send_failed');
    expect(alertBox).toContain('Invalid parameter');
    const summary = byTestId(wrapper, 'meta-summary').text();
    expect(summary).toContain('META_CAPI.STATUS.LAST_SENT');
    expect(summary).toContain('META_CAPI.STATUS.LAST_DAY');
    expect(summary).toContain('META_CAPI.STATUS.WAITING');
    expect(byTestId(wrapper, 'meta-history').exists()).toBe(true);
    wrapper.unmount();
  });

  it('keeps the test button off until the terms are accepted', async () => {
    MetaCapiAPI.getSettings.mockResolvedValue({
      data: configured({ terms_accepted: false }),
    });
    const wrapper = await mountPage();

    expect(
      byTestId(wrapper, 'meta-test-send').attributes('disabled')
    ).toBeDefined();
    expect(byTestId(wrapper, 'meta-test-terms').text()).toBe(
      'META_CAPI.TEST.TERMS_FIRST'
    );
    wrapper.unmount();
  });

  describe('ad costs', () => {
    const ads = {
      permission: 'ok',
      required_permission: 'ads_read',
      accounts: [],
    };
    const shown = (wrapper, id) =>
      wrapper.find(`[data-testid="${id}"]`).exists();

    it('hides the ad accounts with the Ads module off', async () => {
      MetaCapiAPI.getSettings.mockResolvedValue({
        data: configured({ ads: null }),
      });
      const wrapper = await mountPage();

      expect(shown(wrapper, 'meta-ads')).toBe(false);
      expect(shown(wrapper, 'meta-status')).toBe(true);
    });

    it('asks for no token when the Instagram login already reads the ads', async () => {
      const login = { inbox_id: 12, inbox_name: 'Loja', status: 'ok' };
      MetaCapiAPI.getSettings.mockResolvedValue({
        data: settingsData({ module_enabled: false, ads: { ...ads, login } }),
      });
      const wrapper = await mountPage();

      expect(shown(wrapper, 'meta-token')).toBe(false);
      expect(shown(wrapper, 'meta-ads-login')).toBe(true);
    });

    it('shows only the token and the ad accounts with the Conversions API off', async () => {
      MetaCapiAPI.getSettings.mockResolvedValue({
        data: configured({
          module_enabled: false,
          token_status: 'missing_permission',
          token_error: 'whatsapp_business_management',
          ads,
        }),
      });
      const wrapper = await mountPage();

      expect(shown(wrapper, 'meta-token')).toBe(true);
      expect(shown(wrapper, 'meta-ads')).toBe(true);
      ['meta-status', 'meta-inboxes', 'meta-test', 'meta-privacy'].forEach(id =>
        expect(shown(wrapper, id)).toBe(false)
      );
      // The token is fine for the ads: it lacks only what the Conversions API needs.
      expect(
        wrapper
          .get('[data-testid="credential-status-meta"]')
          .attributes('data-state')
      ).toBe('configured');
    });
  });
});
