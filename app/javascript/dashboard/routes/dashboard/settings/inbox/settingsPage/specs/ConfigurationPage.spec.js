import { shallowMount, flushPromises } from '@vue/test-utils';
import { createStore } from 'vuex';
import { useAlert } from 'dashboard/composables';
import ConfigurationPage from '../ConfigurationPage.vue';
import SmtpSettings from '../../SmtpSettings.vue';
import WebhookUrlField from '../../components/WebhookUrlField.vue';
import WhatsappSecretField from '../../components/WhatsappSecretField.vue';
import WhatsappMetaAppField from '../../components/WhatsappMetaAppField.vue';
import InboxHealthAPI from 'dashboard/api/inboxHealth';

vi.mock('dashboard/api/inboxHealth', () => ({
  default: { updateMetaApp: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

vi.mock('dashboard/composables/useWhatsappEmbeddedSignup', () => ({
  useWhatsappEmbeddedSignup: () => ({
    runEmbeddedSignup: vi.fn(),
  }),
}));

const routerPush = vi.fn();
const storeActions = {
  'inboxes/getItem': vi.fn(),
  'inboxes/updateInbox': vi.fn(),
};

const mountComponent = inbox =>
  shallowMount(ConfigurationPage, {
    props: { inbox },
    global: {
      plugins: [
        createStore({
          getters: {
            'globalConfig/isOnChatwootCloud': () => true,
          },
          actions: storeActions,
        }),
      ],
      mocks: {
        $t: (key, values) =>
          values ? `${key} ${JSON.stringify(values)}` : key,
        $route: { params: { accountId: '1' } },
        $router: { push: routerPush },
      },
      stubs: {
        SettingsFieldSection: {
          template: '<section><slot /></section>',
        },
        NextButton: {
          template: '<button><slot /></button>',
        },
        Banner: {
          template: '<div><slot /></div>',
        },
        'woot-code': true,
        'woot-input': true,
        WhatsappBusinessManagementToken: true,
      },
    },
  });

describe('ConfigurationPage', () => {
  it.each([false, true])(
    'shows SMTP settings for email inboxes when IMAP is %s',
    imapEnabled => {
      const inbox = {
        channel_type: 'Channel::Email',
        imap_enabled: imapEnabled,
      };
      const wrapper = mountComponent(inbox);

      expect(wrapper.findComponent(SmtpSettings).exists()).toBe(true);
      expect(wrapper.findComponent(SmtpSettings).props('inbox')).toEqual(inbox);
    }
  );

  it.each([false, true])(
    'hides the forward-to-email block for email inboxes (forwarding_enabled %s)',
    forwardingEnabled => {
      const wrapper = mountComponent({
        channel_type: 'Channel::Email',
        imap_enabled: false,
        forwarding_enabled: forwardingEnabled,
        forward_to_email: 'abc123@example.test',
      });

      expect(wrapper.text()).not.toContain('FORWARD_EMAIL');
      expect(wrapper.find('woot-code-stub').exists()).toBe(false);
      expect(wrapper.find('.bg-n-amber-3').exists()).toBe(false);
      expect(wrapper.findComponent(SmtpSettings).exists()).toBe(true);
    }
  );

  it('shows the WhatsApp reconfigure option for embedded signup inboxes without checking account feature flags', () => {
    const wrapper = mountComponent({
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      provider_config: {
        source: 'embedded_signup',
        webhook_verify_token: 'verify-token',
      },
    });

    expect(wrapper.vm.showWhatsAppReconfigure).toBe(true);
    expect(wrapper.text()).toContain(
      'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_RECONFIGURE_BUTTON'
    );
  });

  it('does not show the WhatsApp reconfigure option for manual WhatsApp inboxes', () => {
    const wrapper = mountComponent({
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      provider_config: {
        source: 'manual_setup_v2',
        webhook_verify_token: 'verify-token',
      },
    });

    expect(wrapper.vm.showWhatsAppReconfigure).toBe(false);
  });
  it('shows the single webhook URL for a manual WhatsApp Cloud inbox', () => {
    const wrapper = mountComponent({
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      callback_webhook_url: 'https://chat.example.test/webhooks/whatsapp',
      provider_config: { source: 'manual_setup_v2', webhook_verify_token: 'x' },
    });

    const field = wrapper.findComponent(WebhookUrlField);
    expect(field.exists()).toBe(true);
    expect(field.props('url')).toBe(
      'https://chat.example.test/webhooks/whatsapp'
    );
  });

  it('does not show the single webhook URL for a 360dialog inbox', () => {
    const wrapper = mountComponent({
      channel_type: 'Channel::Whatsapp',
      provider: 'default',
      callback_webhook_url: 'https://chat.example.test/webhooks/whatsapp/+1',
      provider_config: { webhook_verify_token: 'x' },
    });

    expect(wrapper.findComponent(WebhookUrlField).exists()).toBe(false);
  });

  it('shows the single URL with the Super Admin note and no inbox verify token', () => {
    const wrapper = mountComponent({
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      callback_webhook_url: 'https://chat.example.test/webhooks/whatsapp',
      provider_config: {
        source: 'embedded_signup',
        webhook_verify_token: 'inbox-verify-token',
      },
    });

    expect(wrapper.findComponent(WebhookUrlField).exists()).toBe(true);
    expect(wrapper.text()).not.toContain(
      'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_WEBHOOK_TITLE'
    );
    expect(wrapper.html()).not.toContain('inbox-verify-token');
  });

  const secretFields = wrapper =>
    wrapper
      .findAllComponents(WhatsappSecretField)
      .map(field => [field.props('field'), field.props('mask')]);

  it('shows the access token masked, fetched only on demand', () => {
    const wrapper = mountComponent({
      id: 6,
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      api_key_last_digits: 'f00d',
      provider_config: { source: 'manual_setup_v2' },
    });

    expect(secretFields(wrapper)).toContainEqual(['api_key', '••••••••f00d']);
    expect(wrapper.find('woot-code-stub').exists()).toBe(false);
  });

  it('shows the Super Admin verify token below the single URL, hidden with eye and Copy', () => {
    const wrapper = mountComponent({
      id: 6,
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      callback_webhook_url: 'https://chat.example.test/webhooks/whatsapp',
      webhook_verify_token_configured: true,
      app_secret_configured: true,
      provider_config: { source: 'manual_setup_v2' },
    });

    expect(secretFields(wrapper).map(([field]) => field)).toEqual([
      'webhook_verify_token',
      'api_key',
      'app_secret',
    ]);
    expect(
      wrapper.find('[data-test-id="webhook-token-missing"]').exists()
    ).toBe(false);
    expect(wrapper.find('[data-test-id="app-secret-missing"]').exists()).toBe(
      false
    );
  });

  it('warns when Super Admin has no verify token or the inbox has no app secret', () => {
    const wrapper = mountComponent({
      id: 6,
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      callback_webhook_url: 'https://chat.example.test/webhooks/whatsapp',
      webhook_verify_token_configured: false,
      app_secret_configured: false,
      provider_config: { source: 'manual_setup_v2' },
    });

    expect(secretFields(wrapper).map(([field]) => field)).toEqual(['api_key']);
    expect(
      wrapper.find('[data-test-id="webhook-token-missing"]').exists()
    ).toBe(true);
    expect(wrapper.find('[data-test-id="app-secret-missing"]').exists()).toBe(
      true
    );
  });

  it('keeps the browser from autofilling the access token and app secret fields', () => {
    const wrapper = mountComponent({
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      provider_config: { source: 'manual_setup_v2' },
    });

    ['whatsapp-api-key-input', 'whatsapp-app-secret-input'].forEach(id => {
      const input = wrapper.find(`[data-test-id="${id}"]`);
      expect(input.attributes('type')).toBe('password');
      expect(input.attributes('autocomplete')).toBe('new-password');
      expect(input.attributes('modelvalue')).toBe('');
    });
  });

  it('links a WhatsApp Cloud inbox to its Flows on the account screen', async () => {
    routerPush.mockClear();
    const wrapper = mountComponent({
      id: 6,
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      provider_config: { source: 'manual_setup_v2' },
    });

    const link = wrapper.find('[data-test-id="inbox-flows-link"]');
    expect(link.text()).toBe('WHATSAPP_FLOWS.PAGE.INBOX_LINK');
    await link.trigger('click');

    expect(routerPush).toHaveBeenCalledWith({
      name: 'settings_whatsapp_flows',
      params: { accountId: '1' },
      query: { inbox_id: 6 },
    });
  });

  it('has no Flows link for WhatsApp inboxes outside the Cloud API', () => {
    const wrapper = mountComponent({
      id: 7,
      channel_type: 'Channel::Whatsapp',
      provider: 'default',
      provider_config: { api_key: 'x' },
    });

    expect(wrapper.find('[data-test-id="inbox-flows-link"]').exists()).toBe(
      false
    );
  });

  describe('App ID and app secret of a manual WhatsApp Cloud inbox', () => {
    const manualInbox = {
      id: 6,
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      app_secret_configured: true,
      provider_config: { source: 'manual_setup_v2' },
    };

    const typeSecretAndSave = async (wrapper, appId) => {
      wrapper
        .findComponent(WhatsappMetaAppField)
        .vm.$emit('update:modelValue', appId);
      await wrapper.setData({ whatsAppAppSecret: 'fake-typed-secret' });
      await wrapper.vm.updateWhatsAppAppSecret();
      await flushPromises();
    };

    beforeEach(() => {
      InboxHealthAPI.updateMetaApp.mockReset();
      useAlert.mockReset();
      storeActions['inboxes/getItem'].mockReset();
      storeActions['inboxes/updateInbox'].mockReset();
    });

    it('shows the App ID field before the app secret', () => {
      const wrapper = mountComponent(manualInbox);

      expect(wrapper.findComponent(WhatsappMetaAppField).props('inboxId')).toBe(
        6
      );
    });

    it('does not show the App ID field for embedded signup inboxes', () => {
      const wrapper = mountComponent({
        ...manualInbox,
        provider_config: { source: 'embedded_signup' },
      });

      expect(wrapper.findComponent(WhatsappMetaAppField).exists()).toBe(false);
    });

    it('saves the secret only after Meta confirms it belongs to the App ID', async () => {
      InboxHealthAPI.updateMetaApp.mockResolvedValue({
        data: { app_id: '3003', app_name: 'App QA', secret_matches: true },
      });
      const wrapper = mountComponent(manualInbox);

      await typeSecretAndSave(wrapper, '3003');

      expect(InboxHealthAPI.updateMetaApp).toHaveBeenCalledWith(6, {
        app_id: '3003',
        app_secret: 'fake-typed-secret',
      });
      expect(storeActions['inboxes/updateInbox']).not.toHaveBeenCalled();
      expect(storeActions['inboxes/getItem']).toHaveBeenCalled();
      expect(wrapper.vm.whatsAppAppSecret).toBe('');
      expect(useAlert).toHaveBeenCalledWith(
        'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_CHECKED {"app":"App QA (ID 3003)"}'
      );
    });

    it('says the secret is not of the app, whose it is, and can use that app', async () => {
      InboxHealthAPI.updateMetaApp.mockRejectedValueOnce({
        response: {
          status: 422,
          data: {
            error: 'secret_mismatch',
            app: { id: '3003', name: 'App QA' },
            owner: { id: '4004', name: 'Outro app' },
          },
        },
      });
      const wrapper = mountComponent(manualInbox);

      await typeSecretAndSave(wrapper, '3003');

      const banner = wrapper.get('[data-test-id="app-secret-mismatch"]');
      expect(banner.text()).toContain(
        'WHATSAPP_APP_SECRET_MISMATCH {"app":"App QA (ID 3003)"}'
      );
      expect(banner.text()).toContain(
        'WHATSAPP_APP_SECRET_OWNER {"owner":"Outro app (ID 4004)"}'
      );
      expect(wrapper.vm.whatsAppAppSecret).toBe('fake-typed-secret');

      InboxHealthAPI.updateMetaApp.mockResolvedValueOnce({
        data: { app_id: '4004', app_name: 'Outro app', secret_matches: true },
      });
      await wrapper
        .get('[data-testid="app-secret-use-owner"]')
        .trigger('click');
      await flushPromises();

      expect(InboxHealthAPI.updateMetaApp).toHaveBeenLastCalledWith(6, {
        app_id: '4004',
        app_secret: 'fake-typed-secret',
      });
      expect(
        wrapper.find('[data-test-id="app-secret-mismatch"]').exists()
      ).toBe(false);
    });

    it('saves nothing and says so when Meta does not answer', async () => {
      InboxHealthAPI.updateMetaApp.mockRejectedValueOnce({
        response: { status: 503, data: { error: 'meta_unavailable' } },
      });
      const wrapper = mountComponent(manualInbox);

      await typeSecretAndSave(wrapper, '3003');

      expect(useAlert).toHaveBeenCalledWith(
        'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_APP_SECRET_META_UNAVAILABLE'
      );
      expect(wrapper.vm.whatsAppAppSecret).toBe('fake-typed-secret');
    });

    it('saves the secret as before when no App ID is known', async () => {
      const wrapper = mountComponent(manualInbox);

      await typeSecretAndSave(wrapper, '');

      expect(InboxHealthAPI.updateMetaApp).not.toHaveBeenCalled();
      expect(storeActions['inboxes/updateInbox']).toHaveBeenCalled();
      expect(
        wrapper.find('[data-test-id="app-secret-needs-app-id"]').exists()
      ).toBe(true);
    });
  });

  describe('template sync', () => {
    const whatsappInbox = {
      id: 7,
      channel_type: 'Channel::Whatsapp',
      provider: 'whatsapp_cloud',
      provider_config: { source: 'manual_setup_v2', webhook_verify_token: 'x' },
    };

    const mountWithSync = (inbox, syncTemplates) =>
      shallowMount(ConfigurationPage, {
        props: { inbox },
        global: {
          plugins: [
            createStore({
              getters: { 'globalConfig/isOnChatwootCloud': () => true },
              modules: {
                inboxes: {
                  namespaced: true,
                  actions: { syncTemplates },
                },
              },
            }),
          ],
          mocks: {
            $t: (key, params) =>
              params ? `${key} ${JSON.stringify(params)}` : key,
            $route: { params: { accountId: '1' } },
            $router: { push: routerPush },
          },
          stubs: {
            SettingsFieldSection: { template: '<section><slot /></section>' },
            NextButton: { template: '<button><slot /></button>' },
            'woot-code': true,
            'woot-input': true,
            WhatsappBusinessManagementToken: true,
          },
        },
      });

    beforeEach(() => useAlert.mockClear());

    it.each([
      [401, 'NOT_ALLOWED'],
      [403, 'NOT_ALLOWED'],
      [404, 'NOT_FOUND'],
      [422, 'NOT_WHATSAPP'],
      [500, 'SERVER'],
    ])('says why the sync failed (HTTP %s)', async (status, reason) => {
      const wrapper = mountWithSync(whatsappInbox, () =>
        Promise.reject(Object.assign(new Error('x'), { response: { status } }))
      );

      await wrapper.vm.syncTemplates();
      await flushPromises();

      const [message] = useAlert.mock.calls[0];
      expect(message).toContain(
        'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_ERROR'
      );
      expect(message).toContain(
        `INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_REASONS.${reason}`
      );
      expect(wrapper.vm.isSyncingTemplates).toBe(false);
    });

    it('says the connection failed when there is no server answer', async () => {
      const wrapper = mountWithSync(whatsappInbox, () =>
        Promise.reject(new Error('Network Error'))
      );

      await wrapper.vm.syncTemplates();

      expect(useAlert.mock.calls[0][0]).toContain('REASONS.NO_CONNECTION');
    });

    it('confirms when the sync starts', async () => {
      const wrapper = mountWithSync(whatsappInbox, () => Promise.resolve());

      await wrapper.vm.syncTemplates();

      expect(useAlert).toHaveBeenCalledWith(
        'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_SYNC_SUCCESS'
      );
    });

    it('shows the last sync attempt and hides it when there is none', () => {
      const withDate = mountWithSync(
        {
          ...whatsappInbox,
          message_templates_last_updated: '2026-12-22T19:29:34Z',
        },
        vi.fn()
      );
      const line = withDate.find('[data-test-id="templates-last-sync"]');
      expect(line.exists()).toBe(true);
      expect(line.text()).toContain(
        'INBOX_MGMT.SETTINGS_POPUP.WHATSAPP_TEMPLATES_LAST_SYNC'
      );
      expect(line.text()).toContain('2026');

      const withoutDate = mountWithSync(whatsappInbox, vi.fn());
      expect(
        withoutDate.find('[data-test-id="templates-last-sync"]').exists()
      ).toBe(false);
    });
  });
});
