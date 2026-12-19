import { flushPromises, mount } from '@vue/test-utils';
import CrmAiMcpAccessesAPI from 'dashboard/api/crmAiMcpAccesses';
import AiMcpAccess from '../components/AiMcpAccess.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn(), copy: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('shared/helpers/clipboard', () => ({
  copyTextToClipboard: mocks.copy,
}));
vi.mock('dashboard/api/crmAiMcpAccesses', () => ({
  default: {
    get: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    delete: vi.fn(),
  },
}));

const access = (overrides = {}) => ({
  id: 5,
  name: 'Claude',
  token_hint: 'wxyz',
  can_save_drafts: true,
  can_write_articles: true,
  can_test: false,
  can_publish: false,
  created_by: 'Ana',
  created_at: '2026-12-18T12:00:00Z',
  last_used_at: null,
  working: true,
  ...overrides,
});

const answer = (list, meta = { max_name: 60, max_accesses: 10 }) =>
  CrmAiMcpAccessesAPI.get.mockResolvedValue({ data: { payload: list, meta } });

const mountBlock = async () => {
  const wrapper = mount(AiMcpAccess, { global: { stubs: { Spinner: true } } });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const click = async (wrapper, id) => {
  await find(wrapper, id).trigger('click');
  await flushPromises();
};
const isOn = (wrapper, name) =>
  find(wrapper, `ai-mcp-${name}`).attributes('aria-checked') === 'true';

describe('Configure with an external AI', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    window.chatwootConfig = { hostURL: 'https://chat.example.com/' };
    answer([]);
  });

  afterEach(() => {
    delete window.chatwootConfig;
  });

  it('creates an access with the safe permissions and shows the key only once', async () => {
    CrmAiMcpAccessesAPI.create.mockResolvedValue({
      data: { payload: access({ token: 'cwai_fake-key-wxyz' }) },
    });
    const wrapper = await mountBlock();
    expect(find(wrapper, 'ai-mcp-empty').exists()).toBe(true);
    expect(find(wrapper, 'ai-mcp-code-claude-code').text()).toContain(
      'Bearer CRM_AI_AGENTS.MCP.CONNECT.KEY_PLACEHOLDER'
    );

    await click(wrapper, 'ai-mcp-new');
    expect(isOn(wrapper, 'can_save_drafts')).toBe(true);
    expect(isOn(wrapper, 'can_write_articles')).toBe(true);
    expect(isOn(wrapper, 'can_test')).toBe(false);
    expect(isOn(wrapper, 'can_publish')).toBe(false);

    await wrapper
      .find('[data-testid="ai-mcp-name"] input')
      .setValue(' Claude ');
    await click(wrapper, 'ai-mcp-can_test');
    await find(wrapper, 'ai-mcp-form').trigger('submit');
    await flushPromises();
    expect(CrmAiMcpAccessesAPI.create).toHaveBeenCalledWith({
      name: 'Claude',
      can_save_drafts: true,
      can_write_articles: true,
      can_test: true,
      can_publish: false,
    });

    expect(find(wrapper, 'ai-mcp-key').text()).toBe('cwai_fake-key-wxyz');
    expect(find(wrapper, 'ai-mcp-code-claude-code').text()).toBe(
      'claude mcp add --transport http chatwoot-agentes https://chat.example.com/mcp --header "Authorization: Bearer cwai_fake-key-wxyz"'
    );
    await click(wrapper, 'ai-mcp-copy-key');
    expect(mocks.copy).toHaveBeenCalledWith('cwai_fake-key-wxyz');

    await click(wrapper, 'ai-mcp-key-saved');
    expect(wrapper.html()).not.toContain('cwai_');
    expect(wrapper.findAll('[data-testid="ai-mcp-row"]')).toHaveLength(1);
  });

  it('keeps the form and says why the access was not created', async () => {
    CrmAiMcpAccessesAPI.create.mockRejectedValue({
      response: { data: { message: 'Nome longo demais' } },
    });
    const wrapper = await mountBlock();

    await click(wrapper, 'ai-mcp-new');
    expect(find(wrapper, 'ai-mcp-create').attributes('disabled')).toBeDefined();
    await wrapper.find('[data-testid="ai-mcp-name"] input').setValue('Claude');
    await find(wrapper, 'ai-mcp-form').trigger('submit');
    await flushPromises();

    expect(find(wrapper, 'ai-mcp-error').text()).toBe('Nome longo demais');
    expect(find(wrapper, 'ai-mcp-key').exists()).toBe(false);
  });

  it('changes a permission right away and keeps it as it was when refused', async () => {
    answer([access()]);
    CrmAiMcpAccessesAPI.update.mockResolvedValueOnce({
      data: { payload: access({ can_publish: true }) },
    });
    const wrapper = await mountBlock();

    await click(wrapper, 'ai-mcp-permissions');
    await click(wrapper, 'ai-mcp-can_publish');
    expect(CrmAiMcpAccessesAPI.update).toHaveBeenCalledWith(5, {
      can_publish: true,
    });
    expect(isOn(wrapper, 'can_publish')).toBe(true);

    CrmAiMcpAccessesAPI.update.mockRejectedValueOnce(new Error('offline'));
    await click(wrapper, 'ai-mcp-can_test');
    expect(isOn(wrapper, 'can_test')).toBe(false);
    expect(mocks.alert).toHaveBeenLastCalledWith('CRM_AI_AGENTS.GENERIC_ERROR');
  });

  it('revokes only after a confirmation', async () => {
    answer([access()]);
    CrmAiMcpAccessesAPI.delete.mockResolvedValue({});
    const wrapper = await mountBlock();

    await click(wrapper, 'ai-mcp-revoke');
    expect(CrmAiMcpAccessesAPI.delete).not.toHaveBeenCalled();
    await click(wrapper, 'ai-mcp-confirm-revoke');

    expect(CrmAiMcpAccessesAPI.delete).toHaveBeenCalledWith(5);
    expect(find(wrapper, 'ai-mcp-row').exists()).toBe(false);
  });

  it('shows the last use, the access that stopped and the limit', async () => {
    answer(
      [access(), access({ id: 6, working: false, last_used_at: '2026-12-18' })],
      { max_accesses: 2 }
    );
    const wrapper = await mountBlock();
    const used = wrapper.findAll('[data-testid="ai-mcp-last-used"]');

    expect(used.map(item => item.text())).toEqual([
      'CRM_AI_AGENTS.MCP.NEVER_USED',
      'CRM_AI_AGENTS.MCP.LAST_USED',
    ]);
    expect(wrapper.findAll('[data-testid="ai-mcp-not-working"]')).toHaveLength(
      1
    );
    expect(find(wrapper, 'ai-mcp-new').attributes('disabled')).toBeDefined();
  });

  it('gives the address and an example for each kind of client', async () => {
    const wrapper = await mountBlock();

    expect(find(wrapper, 'ai-mcp-code-endpoint').text()).toBe(
      'https://chat.example.com/mcp'
    );
    const codex = find(wrapper, 'ai-mcp-code-codex').text();
    expect(codex).toContain('[mcp_servers.chatwoot-agentes]');
    expect(codex).toContain(
      'bearer_token_env_var = "CHATWOOT_AGENTES_MCP_KEY"'
    );
    const other = JSON.parse(find(wrapper, 'ai-mcp-code-other').text());
    expect(other.mcpServers['chatwoot-agentes'].url).toBe(
      'https://chat.example.com/mcp'
    );
    await click(wrapper, 'ai-mcp-copy-endpoint');
    expect(mocks.copy).toHaveBeenCalledWith('https://chat.example.com/mcp');
  });
});
