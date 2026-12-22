import { mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import Index from '../Index.vue';

const mocks = vi.hoisted(() => ({ dispatch: vi.fn(), records: [] }));

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
  useStoreGetters: () => ({
    'integrations/getUIFlags': ref({ isFetching: false }),
    'integrations/getAppIntegrations': ref(mocks.records),
    getCurrentAccountId: ref(1),
  }),
}));
vi.mock('vue-router', () => ({ useRouter: () => ({ push: vi.fn() }) }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: name => ({ name, params: { accountId: 1 } }),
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
  default: { template: '<header />' },
}));

describe('Integrations list', () => {
  beforeEach(() => {
    mocks.records.splice(0, mocks.records.length, {
      id: 'webhook',
      name: 'Webhooks',
      description: 'Events',
      enabled: true,
    });
  });

  it('shows API e MCP and Serper.dev first, with an icon and its own page', () => {
    const wrapper = mount(Index, {
      global: {
        stubs: { RouterLink: RouterLinkStub, Button: true, Label: true },
      },
    });

    const cards = wrapper.findAll('.text-heading-3').map(card => card.text());
    expect(cards).toEqual([
      'INTEGRATION_SETTINGS.API_MCP.NAME',
      'INTEGRATION_SETTINGS.SERPER.NAME',
      'Webhooks',
    ]);
    const links = wrapper.findAllComponents(RouterLinkStub);
    expect(links[0].props('to')).toEqual({
      name: 'settings_integrations_api_mcp',
      params: { accountId: 1 },
    });
    expect(links[1].props('to')).toEqual({
      name: 'settings_integrations_serper',
      params: { accountId: 1 },
    });
    expect(links[2].props('to')).toBe(
      '/app/accounts/1/settings/integrations/webhook'
    );
    expect(wrapper.find('.i-lucide-bot').exists()).toBe(true);
    expect(wrapper.find('.i-lucide-search').exists()).toBe(true);
    expect(mocks.dispatch).toHaveBeenCalledWith('integrations/get');
  });
});
