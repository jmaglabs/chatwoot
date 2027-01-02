import Settings, { TAB_ALIASES } from '../Settings.vue';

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

  it('explains an email fetch that keeps failing, with what to do', () => {
    const context = inbox => {
      const ctx = {
        $t: (key, values) => (values ? `${key}:${values.reason}` : key),
        inbox,
      };
      ctx.emailSyncProblem = Settings.computed.emailSyncProblem.call(ctx);
      return ctx;
    };

    const failing = context({ imap_sync_error: 'server' });
    expect(failing.emailSyncProblem).toBe('server');
    expect(Settings.computed.emailSyncWarning.call(failing)).toBe(
      'INBOX_MGMT.EMAIL_SYNC.FAILING:WEBMAIL.SYNC.REASONS.SERVER'
    );

    const working = context({ imap_sync_error: null });
    expect(working.emailSyncProblem).toBe('');
    expect(Settings.computed.emailSyncWarning.call(working)).toBe('');

    // A channel that waits for a new sign in has its own banner.
    const waiting = context({
      imap_sync_error: 'reauthorization',
      reauthorization_required: true,
    });
    expect(waiting.emailSyncProblem).toBe('');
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

  const tabContext = (overrides = {}) => {
    const context = {
      $t: key => key,
      accountId: 1,
      inbox: {},
      selectedTabIndex: 0,
      isFeatureEnabledonAccount: () => false,
      isModuleOn: () => true,
      showConnectionSection: false,
      healthSectionKey: '',
      callsTabKey: '',
      ...overrides,
    };
    context.hasConnectionData =
      Settings.computed.hasConnectionData.call(context);
    context.showBotSection = Settings.computed.showBotSection.call(context);
    context.isTwilioVoiceInbox =
      Settings.computed.isTwilioVoiceInbox.call(context);
    context.tabs = Settings.computed.tabs.call(context);
    context.selectedTabKey = context.tabs[context.selectedTabIndex]?.key;
    return context;
  };
  const keysOf = context => context.tabs.map(tab => tab.key);

  it('groups the settings in few tabs with plain names', () => {
    expect(tabContext().tabs).toEqual([
      { key: 'inbox-settings', name: 'INBOX_MGMT.TABS.GENERAL' },
      { key: 'collaborators', name: 'INBOX_MGMT.TABS.WHO_ANSWERS' },
      { key: 'auto-messages', name: 'INBOX_MGMT.TABS.GREETING_AND_HOURS' },
      { key: 'csat', name: 'INBOX_MGMT.TABS.SATISFACTION' },
      { key: 'configuration', name: 'CRM_SEND_GUARDS.TAB' },
    ]);
  });

  it('offers greeting and hours on every inbox, not only WhatsApp', () => {
    expect(keysOf(tabContext({ isAWhatsAppChannel: false }))).toContain(
      'auto-messages'
    );
    expect(
      keysOf(tabContext({ inbox: { channel_type: 'Channel::Email' } }))
    ).toContain('auto-messages');
  });

  it('offers the start and menu of Messenger only on a Facebook Page', () => {
    expect(keysOf(tabContext({ isAFacebookInbox: true }))).toContain(
      'messenger-profile'
    );
    expect(keysOf(tabContext())).not.toContain('messenger-profile');
  });

  it('names the last tab "Conexão e segurança" when the channel has connection data', () => {
    const withHealth = tabContext({ healthSectionKey: 'twilio-health' });
    expect(withHealth.tabs.at(-1)).toEqual({
      key: 'configuration',
      name: 'INBOX_MGMT.TABS.CONNECTION',
    });
  });

  it('adds the "Perfil" tab after Geral only on WhatsApp Cloud inboxes', () => {
    const cloud = { isAWhatsAppCloudChannel: true };
    const context = tabContext(cloud);
    context.showProfileTab = Settings.computed.showProfileTab.call(context);
    context.tabs = Settings.computed.tabs.call(context);

    expect(keysOf(context).slice(0, 2)).toEqual(['inbox-settings', 'profile']);
    expect(context.tabs[1].name).toBe('INBOX_MGMT.TABS.PROFILE');
    expect(keysOf(tabContext())).not.toContain('profile');

    context.selectedTabKey = 'profile';
    expect(Settings.computed.tabSections.call(context)).toEqual([
      {
        id: 'business-profile',
        label: 'INBOX_MGMT.TAB_SECTIONS.BUSINESS_PROFILE',
      },
      { id: 'account-health', label: 'INBOX_MGMT.TAB_SECTIONS.HEALTH' },
    ]);
    context.selectedTabIndex = 1;
    expect(Settings.computed.tabIntro.call(context)).toEqual({
      title: 'INBOX_MGMT.TABS.PROFILE',
      description: 'INBOX_MGMT.TAB_INTRO.PROFILE',
    });
  });

  it('keeps the WhatsApp Cloud health out of "Conexão e segurança" and adds Verificar webhook there', () => {
    const context = tabContext({
      isAWhatsAppCloudChannel: true,
      shouldShowWhatsAppConfiguration: true,
      showConnectionSection: true,
    });
    context.healthSectionKey = Settings.computed.healthSectionKey.call(context);
    context.showWebhookCheck = Settings.computed.showWebhookCheck.call(context);
    context.selectedTabKey = 'configuration';

    expect(
      Settings.computed.tabSections.call(context).map(item => item.id)
    ).toEqual(['connection', 'webhook-check', 'crm-send-guards']);
  });

  it('adds the pre-chat form on the website chat and the calls tab where there are calls', () => {
    const keys = keysOf(
      tabContext({ isAWebWidgetInbox: true, callsTabKey: 'wa-voice-calls' })
    );
    expect(keys).toContain('pre-chat-form');
    expect(keys.at(-1)).toBe('wa-voice-calls');
  });

  it('lists the sections of the merged tabs, by the old tab keys', () => {
    const sectionsOf = (key, overrides) => {
      const context = tabContext(overrides);
      context.selectedTabKey = key;
      return Settings.computed.tabSections.call(context).map(item => item.id);
    };

    expect(sectionsOf('collaborators', { isModuleOn: () => false })).toEqual([
      'collaborators',
    ]);
    expect(sectionsOf('collaborators')).toEqual([
      'collaborators',
      'bot-configuration',
    ]);
    expect(sectionsOf('auto-messages', { aiAgentsOn: true })).toEqual([
      'greeting',
      'business-hours',
      'away',
      'ai',
    ]);
    expect(
      sectionsOf('auto-messages', {
        aiAgentsOn: true,
        inbox: { channel_type: 'Channel::TwilioVoice' },
      })
    ).toEqual(['business-hours']);
    expect(
      sectionsOf('configuration', {
        showConnectionSection: true,
        healthSectionKey: 'twilio-health',
      })
    ).toEqual(['connection', 'twilio-health', 'crm-send-guards']);
  });

  it('names the bots section "who answers the calls" in a call inbox and lists the calls tab sections', () => {
    const voice = { inbox: { channel_type: 'Channel::TwilioVoice' } };
    const sectionsOf = (key, overrides) => {
      const context = tabContext(overrides);
      context.selectedTabKey = key;
      return Settings.computed.tabSections.call(context);
    };

    expect(sectionsOf('collaborators', voice)[1]).toEqual({
      id: 'bot-configuration',
      label: 'INBOX_MGMT.TAB_SECTIONS.BOTS_VOICE',
    });
    expect(sectionsOf('collaborators')[1].label).toBe(
      'INBOX_MGMT.TAB_SECTIONS.BOTS'
    );
    expect(sectionsOf('twilio-voice', voice)).toEqual([
      { id: 'twilio-number', label: 'INBOX_MGMT.TAB_SECTIONS.CALL_NUMBER' },
      { id: 'twilio-menu', label: 'INBOX_MGMT.TAB_SECTIONS.CALL_MENU' },
      { id: 'twilio-ai-voice', label: 'INBOX_MGMT.TAB_SECTIONS.CALL_AI_VOICE' },
      { id: 'twilio-urls', label: 'INBOX_MGMT.TAB_SECTIONS.CALL_URLS' },
    ]);
  });

  it('shows a title and a short description on top of each tab', () => {
    const context = tabContext({ selectedTabIndex: 2 });
    expect(Settings.computed.tabIntro.call(context)).toEqual({
      title: 'INBOX_MGMT.TABS.GREETING_AND_HOURS',
      description: 'INBOX_MGMT.TAB_INTRO.GREETING_AND_HOURS',
    });

    // Only the safety brakes: that page has its own title.
    const brakes = tabContext({ selectedTabIndex: 4 });
    expect(Settings.computed.tabIntro.call(brakes)).toBeNull();
  });

  describe('tab opened from the URL', () => {
    const toTabs = keys => keys.map(key => ({ key }));
    const early = toTabs(['inbox-settings', 'configuration']);
    const complete = toTabs([
      'inbox-settings',
      'collaborators',
      'wa-voice-calls',
      'configuration',
    ]);
    const buildContext = tab => ({
      $route: { params: { tab } },
      tabs: early,
      selectedTabIndex: 0,
      pendingTabKey: '',
      updateRouteWithoutRefresh: vi.fn(),
      scrollToSection: vi.fn(),
    });
    const loadFeatures = context => {
      context.tabs = complete;
      Settings.watch.tabs.call(context, complete, early);
    };
    const selectedKey = context => context.tabs[context.selectedTabIndex].key;

    it('keeps the same tab when another one is added before it', () => {
      const context = buildContext('configuration');
      Settings.methods.setTabFromRouteParam.call(context);
      loadFeatures(context);

      expect(selectedKey(context)).toBe('configuration');
    });

    it('opens the tab once it becomes available', () => {
      const context = buildContext('wa-voice-calls');
      Settings.methods.setTabFromRouteParam.call(context);
      expect(selectedKey(context)).toBe('inbox-settings');
      loadFeatures(context);

      expect(selectedKey(context)).toBe('wa-voice-calls');
    });

    it('does not override a tab chosen while the others load', () => {
      const context = buildContext('wa-voice-calls');
      Settings.methods.setTabFromRouteParam.call(context);
      Settings.methods.onTabChange.call(context, 1);
      loadFeatures(context);

      expect(selectedKey(context)).toBe('configuration');
    });

    it('goes back to the first tab when the open one is removed', () => {
      const context = { ...buildContext(), selectedTabIndex: 1 };
      Settings.watch.tabs.call(context, early, complete);

      expect(context.selectedTabIndex).toBe(0);
    });

    it('opens the old address of a merged tab at its section in the new tab', () => {
      const context = buildContext('crm-send-guards');
      Settings.methods.setTabFromRouteParam.call(context);

      expect(selectedKey(context)).toBe('configuration');
      expect(context.updateRouteWithoutRefresh).toHaveBeenCalledWith(1);
      expect(context.scrollToSection).toHaveBeenCalledWith('crm-send-guards');
    });

    it('maps every old tab to the tab that has it now', () => {
      expect(TAB_ALIASES).toEqual({
        'business-hours': 'auto-messages',
        'bot-configuration': 'collaborators',
        'whatsapp-health': 'profile',
        'twilio-health': 'configuration',
        'crm-send-guards': 'configuration',
      });
    });
  });
});
