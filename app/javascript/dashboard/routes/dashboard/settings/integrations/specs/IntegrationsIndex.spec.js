import { mount, flushPromises, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import Index from '../Index.vue';
import CrmAiAPI from 'dashboard/api/crmAi';
import MetaCapiAPI from 'dashboard/api/metaCapi';
import GoogleAdsAPI from 'dashboard/api/googleAds';

const mocks = vi.hoisted(() => ({
  dispatch: vi.fn(),
  records: [],
  aiOn: true,
  hash: '',
}));

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
  useStoreGetters: () => ({
    'integrations/getUIFlags': ref({ isFetching: false }),
    'integrations/getAppIntegrations': ref(mocks.records),
    getCurrentAccountId: ref(1),
  }),
}));
vi.mock('vue-router', () => ({
  useRouter: () => ({ push: vi.fn() }),
  useRoute: () => ({ hash: mocks.hash }),
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('dashboard/api/metaCapi', () => ({
  default: { getSettings: vi.fn() },
}));
vi.mock('dashboard/api/googleAds', () => ({
  default: { getSettings: vi.fn() },
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params) => ({
      name,
      params: { accountId: 1, ...params },
    }),
    isModuleOn: () => mocks.aiOn,
  }),
}));
vi.mock('dashboard/modules/command-bar/composables/usePageCommands', () => ({
  usePageCommands: vi.fn(),
  recordCommands: vi.fn(),
}));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: text => text }),
}));
vi.mock('../../SettingsLayout.vue', () => ({
  default: {
    template: '<div><slot name="header" /><slot name="body" /></div>',
  },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: {
    name: 'BaseSettingsHeader',
    props: ['searchQuery'],
    emits: ['update:searchQuery'],
    template: '<header />',
  },
}));

// Fictional data only: the hint is the end of a made-up key.
const key = (id, overrides = {}) => ({
  id,
  key_present: false,
  key_hint: null,
  ...overrides,
});
const AI_SETTINGS = {
  settings: { encryption_available: true },
  provider_status: {
    providers: [
      key('openai', { key_present: true, key_hint: 'f4k3' }),
      key('anthropic'),
      key('gemini'),
    ],
  },
  voice: {
    providers: [
      key('elevenlabs', {
        key_present: true,
        key_hint: '0000',
        enabled: false,
      }),
    ],
  },
  web_search: {
    providers: [
      key('tavily'),
      key('serper', { key_present: true, key_hint: '1111', enabled: true }),
    ],
  },
};
const STUBS = {
  RouterLink: RouterLinkStub,
  Button: true,
  Label: {
    props: ['label', 'color'],
    template: '<span class="status" :data-color="color">{{ label }}</span>',
  },
};
const mountPage = async () => {
  const wrapper = mount(Index, { global: { stubs: STUBS } });
  await flushPromises();
  return wrapper;
};
const groupIds = wrapper =>
  wrapper
    .findAll('section[data-testid^="integrations-group-"]')
    .map(section =>
      section.attributes('id').replace('integrations-group-', '')
    );
const cardLink = (wrapper, id) =>
  wrapper
    .get(`[data-testid="integration-card-${id}"]`)
    .findComponent(RouterLinkStub)
    .props('to');

describe('Integrations list', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.aiOn = true;
    mocks.hash = '';
    CrmAiAPI.getSettings.mockResolvedValue({ data: AI_SETTINGS });
    // Ads off by default (no answer): the existing groups stay as they were.
    MetaCapiAPI.getSettings.mockRejectedValue(new Error('off'));
    GoogleAdsAPI.getSettings.mockRejectedValue(new Error('off'));
    mocks.records.splice(0, mocks.records.length, {
      id: 'webhook',
      name: 'Webhooks',
      description: 'Events',
      enabled: true,
    });
  });

  it('groups the keys of the account by kind, then the other integrations', async () => {
    const wrapper = await mountPage();

    expect(groupIds(wrapper)).toEqual(['ai', 'voice', 'web_search', 'other']);
    expect(wrapper.findAll('h2').map(title => title.text())).toEqual([
      'INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.AI.TITLE',
      'INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.VOICE.TITLE',
      'INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.WEB_SEARCH.TITLE',
      'INTEGRATION_SETTINGS.CREDENTIALS.GROUPS.OTHER.TITLE',
    ]);
    const ai = wrapper.get('[data-testid="integrations-group-ai"]');
    expect(ai.findAll('.text-heading-3').map(card => card.text())).toEqual([
      'OpenAI',
      'Anthropic',
      'Gemini',
    ]);
    expect(ai.findAll('.status').map(status => status.text())).toEqual([
      'INTEGRATION_SETTINGS.CREDENTIALS.STATE.CONFIGURED',
      'INTEGRATION_SETTINGS.CREDENTIALS.STATE.MISSING',
      'INTEGRATION_SETTINGS.CREDENTIALS.STATE.MISSING',
    ]);
    expect(
      wrapper.get('[data-testid="integration-card-elevenlabs"] .status').text()
    ).toBe('INTEGRATION_SETTINGS.CREDENTIALS.STATE.OFF');
    expect(cardLink(wrapper, 'anthropic')).toEqual({
      name: 'settings_integrations_credential',
      params: { accountId: 1, group: 'ai', service: 'anthropic' },
    });
    expect(cardLink(wrapper, 'elevenlabs')).toEqual({
      name: 'settings_integrations_credential',
      params: { accountId: 1, group: 'voice', service: 'elevenlabs' },
    });
    // No key ever reaches this page: only its status.
    expect(wrapper.html()).not.toContain('f4k3');
  });

  it('shows OpenRouter once, in IA, with what its one key unlocks', async () => {
    // Fictional data only: an invented key end.
    const openrouter = { key_present: true, key_hint: '2222', enabled: true };
    CrmAiAPI.getSettings.mockResolvedValue({
      data: {
        ...AI_SETTINGS,
        provider_status: {
          providers: [
            ...AI_SETTINGS.provider_status.providers,
            key('openrouter', openrouter),
          ],
        },
        voice: {
          providers: [
            ...AI_SETTINGS.voice.providers,
            key('openrouter', openrouter),
          ],
        },
      },
    });
    const wrapper = await mountPage();

    const cards = wrapper.findAll(
      '[data-testid="integration-card-openrouter"]'
    );
    expect(cards).toHaveLength(1);
    const ai = wrapper.get('[data-testid="integrations-group-ai"]');
    expect(
      ai.find('[data-testid="integration-card-openrouter"]').exists()
    ).toBe(true);
    expect(cards[0].text()).toContain(
      'INTEGRATION_SETTINGS.CREDENTIALS.SERVICES.OPENROUTER.CARD'
    );
    expect(cards[0].find('.status').text()).toBe(
      'INTEGRATION_SETTINGS.CREDENTIALS.STATE.CONFIGURED'
    );
    expect(cardLink(wrapper, 'openrouter')).toEqual({
      name: 'settings_integrations_credential',
      params: { accountId: 1, group: 'ai', service: 'openrouter' },
    });
    expect(wrapper.html()).not.toContain('2222');
  });

  it('keeps Serper.dev on its own page, with its status', async () => {
    const wrapper = await mountPage();
    const serper = wrapper.get('[data-testid="integration-card-serper"]');

    expect(serper.get('.text-heading-3').text()).toBe(
      'INTEGRATION_SETTINGS.SERPER.NAME'
    );
    expect(serper.get('.status').text()).toBe(
      'INTEGRATION_SETTINGS.CREDENTIALS.STATE.CONFIGURED'
    );
    expect(cardLink(wrapper, 'serper')).toEqual({
      name: 'settings_integrations_serper',
      params: { accountId: 1 },
    });
  });

  it('keeps API e MCP and the server integrations in the last group', async () => {
    const wrapper = await mountPage();
    const other = wrapper.get('[data-testid="integrations-group-other"]');

    expect(other.findAll('.text-heading-3').map(card => card.text())).toEqual([
      'INTEGRATION_SETTINGS.API_MCP.NAME',
      'Webhooks',
    ]);
    expect(cardLink(wrapper, 'api_mcp')).toEqual({
      name: 'settings_integrations_api_mcp',
      params: { accountId: 1 },
    });
    expect(cardLink(wrapper, 'webhook')).toBe(
      '/app/accounts/1/settings/integrations/webhook'
    );
    expect(wrapper.find('.i-lucide-bot').exists()).toBe(true);
    expect(mocks.dispatch).toHaveBeenCalledWith('integrations/get');
  });

  it('points the inbox credentials to the inboxes', async () => {
    const wrapper = await mountPage();
    const note = wrapper.get('[data-testid="integrations-inbox-note"]');
    expect(note.text()).toContain(
      'INTEGRATION_SETTINGS.CREDENTIALS.INBOX_NOTE'
    );
    expect(note.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'settings_inbox_list',
      params: { accountId: 1 },
    });
  });

  it('shows only Serper.dev and the rest without the AI module', async () => {
    mocks.aiOn = false;
    const wrapper = await mountPage();

    expect(CrmAiAPI.getSettings).not.toHaveBeenCalled();
    expect(groupIds(wrapper)).toEqual(['web_search', 'other']);
    expect(cardLink(wrapper, 'serper').name).toBe(
      'settings_integrations_serper'
    );
  });

  it('still lists the other integrations when the keys fail to load', async () => {
    CrmAiAPI.getSettings.mockRejectedValue(new Error('offline'));
    const wrapper = await mountPage();
    expect(groupIds(wrapper)).toEqual(['web_search', 'other']);
  });

  it('searches every group and hides the empty ones', async () => {
    const wrapper = await mountPage();
    await wrapper
      .findComponent({ name: 'BaseSettingsHeader' })
      .vm.$emit('update:searchQuery', 'Anthropic');

    expect(groupIds(wrapper)).toEqual(['ai']);
    expect(wrapper.findAll('.text-heading-3').map(card => card.text())).toEqual(
      ['Anthropic']
    );
    expect(
      wrapper.find('[data-testid="integrations-inbox-note"]').exists()
    ).toBe(false);
  });

  it('scrolls to the group in the address', async () => {
    mocks.hash = '#voice';
    const scrollIntoView = vi.fn();
    const original = document.getElementById;
    const spy = vi
      .spyOn(document, 'getElementById')
      .mockImplementation(id =>
        id === 'integrations-group-voice'
          ? { scrollIntoView }
          : original.call(document, id)
      );
    await mountPage();
    expect(scrollIntoView).toHaveBeenCalledWith({ block: 'start' });
    spy.mockRestore();
  });

  describe('ads', () => {
    it('shows the Meta token and the Google login with their status', async () => {
      MetaCapiAPI.getSettings.mockResolvedValue({
        data: {
          module_enabled: true,
          token_configured: true,
          token_hint: 'f4k3',
          token_status: 'invalid',
        },
      });
      GoogleAdsAPI.getSettings.mockResolvedValue({
        data: { connected: true, token_status: 'ok' },
      });
      const wrapper = await mountPage();

      expect(groupIds(wrapper)).toEqual([
        'ai',
        'voice',
        'web_search',
        'ads',
        'other',
      ]);
      const ads = wrapper.get('[data-testid="integrations-group-ads"]');
      expect(ads.findAll('.text-heading-3').map(card => card.text())).toEqual([
        'Meta',
        'Google Ads',
      ]);
      expect(ads.findAll('.status').map(status => status.text())).toEqual([
        'INTEGRATION_SETTINGS.CREDENTIALS.STATE.REFUSED',
        'INTEGRATION_SETTINGS.CREDENTIALS.STATE.CONFIGURED',
      ]);
      expect(cardLink(wrapper, 'meta')).toEqual({
        name: 'settings_integrations_credential',
        params: { accountId: 1, group: 'ads', service: 'meta' },
      });
      expect(cardLink(wrapper, 'google_ads')).toEqual({
        name: 'settings_integrations_credential',
        params: { accountId: 1, group: 'ads', service: 'google_ads' },
      });
      expect(wrapper.html()).not.toContain('f4k3');
    });

    it('does not ask Google without the Ads module', async () => {
      mocks.aiOn = false;
      MetaCapiAPI.getSettings.mockResolvedValue({
        data: { module_enabled: true, token_configured: false },
      });
      const wrapper = await mountPage();

      expect(GoogleAdsAPI.getSettings).not.toHaveBeenCalled();
      const ads = wrapper.get('[data-testid="integrations-group-ads"]');
      expect(ads.findAll('.text-heading-3').map(card => card.text())).toEqual([
        'Meta',
      ]);
    });
  });
});
