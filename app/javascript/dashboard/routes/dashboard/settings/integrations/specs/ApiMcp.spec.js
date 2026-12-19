import { mount, RouterLinkStub } from '@vue/test-utils';
import ApiMcp from '../ApiMcp.vue';

const isModuleOn = vi.fn(() => true);
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }), isModuleOn }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('../../../crm/aiAgents/components/AiMcpAccess.vue', () => ({
  default: { template: '<section data-testid="ai-mcp-access" />' },
}));
vi.mock('../../SettingsLayout.vue', () => ({
  default: {
    template: '<div><slot name="header" /><slot name="body" /></div>',
  },
}));
vi.mock('../../components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description', 'backButtonLabel'],
    template: '<header><h1>{{ title }}</h1><p>{{ description }}</p></header>',
  },
}));

const mountPage = () =>
  mount(ApiMcp, { global: { stubs: { RouterLink: RouterLinkStub } } });
const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('Settings > Integrations > API e MCP', () => {
  beforeEach(() => isModuleOn.mockReturnValue(true));

  it('has the accesses for an external AI, the API token and the API reference', () => {
    const wrapper = mountPage();

    expect(wrapper.find('h1').text()).toBe('INTEGRATION_SETTINGS.API_MCP.NAME');
    expect(find(wrapper, 'ai-mcp-access').exists()).toBe(true);
    expect(find(wrapper, 'api-mcp-module-off').exists()).toBe(false);
    expect(
      wrapper
        .findAllComponents(RouterLinkStub)
        .map(link => link.props('to').name)
    ).toEqual(['profile_settings_index', 'agent_bots']);
    const reference = find(wrapper, 'api-mcp-reference');
    expect(reference.attributes('href')).toBe('/api-reference');
    expect(reference.attributes('target')).toBe('_blank');
  });

  it('says why there is no access to create when the AI agents are off', () => {
    isModuleOn.mockReturnValue(false);
    const wrapper = mountPage();

    expect(find(wrapper, 'ai-mcp-access').exists()).toBe(false);
    expect(find(wrapper, 'api-mcp-module-off').text()).toBe(
      'INTEGRATION_SETTINGS.API_MCP.MODULE_OFF'
    );
    expect(find(wrapper, 'api-mcp-api').exists()).toBe(true);
    expect(isModuleOn).toHaveBeenCalledWith('ai_agents');
  });
});
