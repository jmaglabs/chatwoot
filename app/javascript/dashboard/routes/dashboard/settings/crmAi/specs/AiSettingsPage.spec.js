import { mount, RouterLinkStub } from '@vue/test-utils';
import AiSettingsPage from '../AiSettingsPage.vue';
import crmAiRoutes from '../crmAi.routes';

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('../Provider.vue', () => ({
  default: { template: '<section data-testid="provider-stub" />' },
}));
vi.mock('../OpenRouterKey.vue', () => ({
  default: { template: '<section data-testid="openrouter-stub" />' },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<header><h1>{{ title }}</h1><p>{{ description }}</p></header>',
  },
}));
vi.mock('../../SettingsLayout.vue', () => ({
  default: {
    template: '<div><slot name="header" /><slot name="body" /></div>',
  },
}));

describe('Settings > Inteligência artificial', () => {
  it('shows the provider and OpenRouter sections and links to the costs', () => {
    const wrapper = mount(AiSettingsPage, {
      global: { stubs: { RouterLink: RouterLinkStub } },
    });

    expect(wrapper.get('h1').text()).toBe('CRM_AI.SETTINGS_PAGE.TITLE');
    expect(wrapper.find('[data-testid="provider-stub"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="openrouter-stub"]').exists()).toBe(true);
    expect(
      wrapper
        .get('[data-testid="ai-settings-costs"]')
        .findComponent(RouterLinkStub)
        .props('to')
    ).toEqual({
      name: 'crm_ai_agents_index',
      params: {},
      query: { tab: 'costs' },
    });
  });

  it('is a page for account administrators only', () => {
    const page = crmAiRoutes.routes[0].children[0];

    expect(page.name).toBe('settings_ai');
    expect(page.meta.permissions).toEqual(['administrator']);
  });
});
