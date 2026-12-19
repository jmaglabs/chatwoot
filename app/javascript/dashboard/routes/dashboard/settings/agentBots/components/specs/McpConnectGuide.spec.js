import { mount, RouterLinkStub } from '@vue/test-utils';
import McpConnectGuide from '../McpConnectGuide.vue';

const copyTextToClipboard = vi.fn();
const useAlert = vi.fn();

vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: (...args) => copyTextToClipboard(...args),
}));
vi.mock('dashboard/composables', () => ({
  useAlert: (...args) => useAlert(...args),
}));
const isModuleOn = vi.fn(() => true);
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }), isModuleOn }),
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));

const mountGuide = () =>
  mount(McpConnectGuide, {
    global: {
      stubs: {
        RouterLink: RouterLinkStub,
        Button: {
          template: '<button @click="$emit(\'click\')"><slot /></button>',
        },
      },
    },
  });

describe('McpConnectGuide', () => {
  beforeEach(() => {
    window.chatwootConfig = { hostURL: 'https://chat.example.com/' };
    copyTextToClipboard.mockReset();
    useAlert.mockReset();
  });

  afterEach(() => {
    delete window.chatwootConfig;
  });

  it('shows the server address and the Claude and Codex examples', () => {
    const wrapper = mountGuide();

    expect(wrapper.find('[data-testid="mcp-code-endpoint"]').text()).toBe(
      'https://chat.example.com/mcp'
    );
    expect(wrapper.find('[data-testid="mcp-code-claude"]').text()).toBe(
      'claude mcp add --transport http chatwoot https://chat.example.com/mcp --header "Authorization: Bearer SEU_TOKEN_DO_ROBO"'
    );
    const codex = wrapper.find('[data-testid="mcp-code-codex"]').text();
    expect(codex).toContain('[mcp_servers.chatwoot]');
    expect(codex).toContain('url = "https://chat.example.com/mcp"');
    expect(codex).toContain('bearer_token_env_var = "CHATWOOT_MCP_TOKEN"');
  });

  it('links to the access that configures the AI agents, when the account has them', () => {
    expect(mountGuide().findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'settings_integrations_api_mcp',
      hash: '#external-ai',
    });

    isModuleOn.mockReturnValueOnce(false);
    expect(mountGuide().findComponent(RouterLinkStub).exists()).toBe(false);
  });

  it('copies an example and confirms it', async () => {
    const wrapper = mountGuide();

    await wrapper.find('[data-testid="mcp-copy-endpoint"]').trigger('click');

    expect(copyTextToClipboard).toHaveBeenCalledWith(
      'https://chat.example.com/mcp'
    );
    expect(useAlert).toHaveBeenCalledWith('AGENT_BOTS.MCP.COPIED');
  });
});
