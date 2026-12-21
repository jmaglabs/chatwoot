import Settings from '../Settings.vue';

const computeWhatsappUnauthorized = context =>
  Settings.computed.whatsappUnauthorized.call(context);

describe('Inbox Settings', () => {
  it('shows WhatsApp reauthorization for embedded signup inboxes without checking account feature flags', () => {
    const isFeatureEnabledonAccount = vi.fn(() => false);

    const result = computeWhatsappUnauthorized({
      accountId: 1,
      isAWhatsAppCloudChannel: true,
      isEmbeddedSignupWhatsApp: true,
      isFeatureEnabledonAccount,
      isOnChatwootCloud: true,
      inbox: {
        reauthorization_required: true,
      },
    });

    expect(result).toBe(true);
    expect(isFeatureEnabledonAccount).not.toHaveBeenCalled();
  });

  it('does not show WhatsApp reauthorization for manual WhatsApp inboxes', () => {
    const result = computeWhatsappUnauthorized({
      isAWhatsAppCloudChannel: true,
      isEmbeddedSignupWhatsApp: false,
      inbox: {
        reauthorization_required: true,
      },
    });

    expect(result).toBe(false);
  });

  it('asks a manual WhatsApp Cloud inbox for a new token once Meta refused it', () => {
    const tokenRejected = context =>
      Settings.computed.whatsappTokenRejected.call({
        isAWhatsAppCloudChannel: true,
        isEmbeddedSignupWhatsApp: false,
        ...context,
      });

    expect(tokenRejected({ inbox: { meta_token_rejected: true } })).toBe(true);
    expect(tokenRejected({ inbox: { meta_token_rejected: false } })).toBe(
      false
    );
    // Embedded signup keeps its own reconnect banner.
    expect(
      tokenRejected({
        isEmbeddedSignupWhatsApp: true,
        inbox: { meta_token_rejected: true },
      })
    ).toBe(false);
  });

  it('warns on an inbox whose channel resource was turned off', () => {
    const context = features => {
      const ctx = {
        $t: (key, values) => (values ? `${key}:${values.module}` : key),
        accountId: 1,
        getAccount: () => ({ id: 1, features }),
        inbox: { channel_type: 'Channel::Telegram' },
      };
      ctx.offChannelModule = Settings.computed.offChannelModule.call(ctx);
      return ctx;
    };

    const off = context({ channel_api: true });
    expect(off.offChannelModule).toBe('channel_telegram');
    expect(Settings.computed.offChannelWarning.call(off)).toBe(
      'ACCOUNT_MODULES.RESOURCE_OFF.INBOX_WARNING:ACCOUNT_MODULES.NAMES.channel_telegram'
    );

    const on = context({ channel_telegram: true });
    expect(on.offChannelModule).toBeNull();
    expect(Settings.computed.offChannelWarning.call(on)).toBe('');
  });

  it('offers the safety brakes tab on every inbox', () => {
    const tabs = Settings.computed.tabs.call({
      $t: key => key,
      accountId: 1,
      inbox: {},
      isFeatureEnabledonAccount: () => false,
      isModuleOn: () => true,
    });

    expect(tabs.at(-1)).toEqual({
      key: 'crm-send-guards',
      name: 'CRM_SEND_GUARDS.TAB',
    });
  });

  it('offers the greeting and away tab only on WhatsApp inboxes', () => {
    const keysFor = isAWhatsAppChannel =>
      Settings.computed.tabs
        .call({
          $t: key => key,
          accountId: 1,
          inbox: {},
          isAWhatsAppChannel,
          isFeatureEnabledonAccount: () => false,
          isModuleOn: () => true,
        })
        .map(tab => tab.key);

    expect(keysFor(true)).toContain('auto-messages');
    expect(keysFor(false)).not.toContain('auto-messages');
  });

  it('hides the bot tab only when both bot modules are off', () => {
    const keysWith = isModuleOn =>
      Settings.computed.tabs
        .call({
          $t: key => key,
          accountId: 1,
          inbox: {},
          isFeatureEnabledonAccount: () => false,
          isModuleOn,
        })
        .map(tab => tab.key);

    expect(keysWith(() => false)).not.toContain('bot-configuration');
    expect(keysWith(flag => flag === 'agent_bots')).toContain(
      'bot-configuration'
    );
  });

  describe('tab opened from the URL', () => {
    const toTabs = keys => keys.map(key => ({ key }));
    const early = toTabs(['inbox-settings', 'crm-send-guards']);
    const complete = toTabs([
      'inbox-settings',
      'bot-configuration',
      'crm-send-guards',
    ]);
    const buildContext = tab => ({
      $route: { params: { tab } },
      tabs: early,
      selectedTabIndex: 0,
      pendingTabKey: '',
      updateRouteWithoutRefresh: vi.fn(),
    });
    const loadFeatures = context => {
      context.tabs = complete;
      Settings.watch.tabs.call(context, complete, early);
    };
    const selectedKey = context => context.tabs[context.selectedTabIndex].key;

    it('keeps the same tab when another one is added before it', () => {
      const context = buildContext('crm-send-guards');
      Settings.methods.setTabFromRouteParam.call(context);
      loadFeatures(context);

      expect(selectedKey(context)).toBe('crm-send-guards');
    });

    it('opens the tab once it becomes available', () => {
      const context = buildContext('bot-configuration');
      Settings.methods.setTabFromRouteParam.call(context);
      expect(selectedKey(context)).toBe('inbox-settings');
      loadFeatures(context);

      expect(selectedKey(context)).toBe('bot-configuration');
    });

    it('does not override a tab chosen while the others load', () => {
      const context = buildContext('bot-configuration');
      Settings.methods.setTabFromRouteParam.call(context);
      Settings.methods.onTabChange.call(context, 1);
      loadFeatures(context);

      expect(selectedKey(context)).toBe('crm-send-guards');
    });

    it('goes back to the first tab when the open one is removed', () => {
      const context = { ...buildContext(), selectedTabIndex: 1 };
      Settings.watch.tabs.call(context, early, complete);

      expect(context.selectedTabIndex).toBe(0);
    });
  });
});
