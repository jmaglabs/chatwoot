import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAiToolsAPI from 'dashboard/api/crmAiTools';
import AiAgentTools from '../components/AiAgentTools.vue';
import AiToolFormPage from '../pages/AiToolFormPage.vue';
import AiToolsIndexPage from '../pages/AiToolsIndexPage.vue';

const adminRole = vi.hoisted(() => ({ value: true }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => adminRole.value) }) };
});

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  replace: vi.fn(),
  push: vi.fn(),
  params: {},
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: mocks.params }),
  useRouter: () => ({ push: mocks.push, replace: mocks.replace }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAiTools', () => ({
  default: {
    get: vi.fn(),
    show: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    delete: vi.fn(),
    test: vi.fn(),
    discover: vi.fn(),
  },
}));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: { props: ['title'], template: '<h1>{{ title }}</h1>' },
}));

const id = name => `[data-testid="${name}"]`;
const stubs = { RouterLink: RouterLinkStub, Spinner: true };

const orderSchema = {
  type: 'object',
  properties: { order_id: { type: 'string' } },
  required: ['order_id'],
};
const getOrder = {
  name: 'get_order',
  description: 'Busca o pedido.',
  input_schema: orderSchema,
  read_only: true,
};
const cancelOrder = {
  name: 'cancel_order',
  description: 'Cancela o pedido.',
  input_schema: orderSchema,
  read_only: false,
};
const listed = (item, overrides = {}) => ({
  title: null,
  too_large: false,
  ...item,
  ...overrides,
});

const savedServer = (overrides = {}) => ({
  id: 7,
  kind: 'mcp',
  name: 'Pedidos',
  description: 'Servidor de pedidos.',
  enabled: true,
  http_method: 'POST',
  url: 'https://mcp.example.com/mcp',
  auth_type: 'bearer',
  auth_header_name: null,
  parameters: [],
  body_template: null,
  mcp_tools: [getOrder, cancelOrder],
  secret_hint: 'cdef',
  has_secret: true,
  ai_name: null,
  agents: [],
  ...overrides,
});

const listOf = payload => ({
  data: { payload, meta: { max_tools: 30, encryption_available: true } },
});
const found = tools => ({
  data: { payload: { ok: true, status: 'ok', latency_ms: 40, tools } },
});

describe('Servers MCP', () => {
  beforeEach(() => {
    mocks.params = {};
  });

  it('shows a server in the list with how many tools it allows', async () => {
    CrmAiToolsAPI.get.mockResolvedValue(listOf([savedServer()]));
    const wrapper = mount(AiToolsIndexPage, { global: { stubs } });
    await flushPromises();

    expect(wrapper.find(id('ai-tool-mcp-badge')).exists()).toBe(true);
    expect(wrapper.get(id('ai-tool-address')).text()).toBe(
      'CRM_AI_TOOLS.LIST.MCP_ADDRESS'
    );
  });

  describe('form', () => {
    const mountForm = async () => {
      const wrapper = mount(AiToolFormPage, { global: { stubs } });
      await flushPromises();
      return wrapper;
    };

    it('lists the tools of a new server, keeps the chosen ones and creates it', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(listOf([]));
      CrmAiToolsAPI.discover.mockResolvedValue(
        found([
          listed(getOrder, { title: 'Pedido' }),
          listed(cancelOrder),
          listed({ name: 'huge', input_schema: {} }, { too_large: true }),
        ])
      );
      CrmAiToolsAPI.create.mockResolvedValue({
        data: { payload: savedServer() },
      });
      const wrapper = await mountForm();

      await wrapper.get(id('ai-tool-kind-mcp')).setValue(true);
      expect(wrapper.find(id('ai-tool-method')).exists()).toBe(false);
      expect(wrapper.find(id('ai-tool-test')).exists()).toBe(false);
      expect(wrapper.find(id('ai-tool-mcp-empty')).exists()).toBe(true);

      await wrapper.get(id('ai-tool-name')).setValue('Pedidos');
      await wrapper
        .get(id('ai-tool-description'))
        .setValue('Servidor de pedidos.');
      await wrapper.get(id('ai-tool-url')).setValue('https://mcp.example.com');
      await wrapper.get(id('ai-tool-secret')).setValue('segredo-ficticio');
      await wrapper.get(id('ai-tool-mcp-list')).trigger('click');
      await flushPromises();

      const sent = CrmAiToolsAPI.discover.mock.calls[0][0];
      expect(sent).toMatchObject({
        kind: 'mcp',
        url: 'https://mcp.example.com',
        secret: 'segredo-ficticio',
      });
      expect(sent).not.toHaveProperty('mcp_tools');
      expect(sent).not.toHaveProperty('id');

      const rows = wrapper.findAll(id('ai-tool-mcp-row'));
      expect(rows).toHaveLength(3);
      expect(rows[0].find(id('ai-tool-mcp-read-only')).exists()).toBe(true);
      expect(rows[1].find(id('ai-tool-mcp-read-only')).exists()).toBe(false);
      expect(rows[2].find(id('ai-tool-mcp-too-large')).exists()).toBe(true);
      expect(
        rows[2].get(id('ai-tool-mcp-check')).attributes('disabled')
      ).toBeDefined();

      await rows[0].get(id('ai-tool-mcp-check')).setValue(true);
      await wrapper.get(id('ai-tool-save')).trigger('click');
      await flushPromises();

      expect(CrmAiToolsAPI.create).toHaveBeenCalledWith({
        kind: 'mcp',
        name: 'Pedidos',
        description: 'Servidor de pedidos.',
        url: 'https://mcp.example.com',
        auth_type: 'bearer',
        auth_header_name: null,
        secret: 'segredo-ficticio',
        mcp_tools: [getOrder],
      });
    });

    it('asks to choose a tool before saving', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(listOf([]));
      const wrapper = await mountForm();

      await wrapper.get(id('ai-tool-kind-mcp')).setValue(true);
      await wrapper.get(id('ai-tool-name')).setValue('Pedidos');
      await wrapper.get(id('ai-tool-description')).setValue('Servidor.');
      await wrapper.get(id('ai-tool-url')).setValue('https://mcp.example.com');
      await wrapper.get(id('ai-tool-secret')).setValue('segredo-ficticio');
      await wrapper.get(id('ai-tool-save')).trigger('click');

      expect(wrapper.get(id('ai-tool-error')).text()).toBe(
        'CRM_AI_TOOLS.FORM.ERRORS.MCP_TOOLS'
      );
      expect(CrmAiToolsAPI.create).not.toHaveBeenCalled();
    });

    it('opens a saved server with its tools and marks the ones the server lost', async () => {
      mocks.params = { toolId: '7' };
      CrmAiToolsAPI.get.mockResolvedValue(listOf([savedServer()]));
      CrmAiToolsAPI.show.mockResolvedValue({
        data: { payload: savedServer() },
      });
      const newSchema = { type: 'object', properties: {} };
      CrmAiToolsAPI.discover.mockResolvedValue(
        found([listed(getOrder, { input_schema: newSchema })])
      );
      CrmAiToolsAPI.update.mockResolvedValue({
        data: { payload: savedServer() },
      });
      const wrapper = await mountForm();

      expect(wrapper.find(id('ai-tool-kind')).exists()).toBe(false);
      expect(wrapper.find(id('ai-tool-ai-name')).exists()).toBe(false);
      const checks = wrapper.findAll(id('ai-tool-mcp-check'));
      expect(checks.map(check => check.element.checked)).toEqual([true, true]);

      await wrapper.get(id('ai-tool-mcp-list')).trigger('click');
      await flushPromises();

      expect(CrmAiToolsAPI.discover.mock.calls[0][0].id).toBe(7);
      const rows = wrapper.findAll(id('ai-tool-mcp-row'));
      expect(rows).toHaveLength(2);
      expect(rows[1].find(id('ai-tool-mcp-gone')).exists()).toBe(true);

      await rows[1].get(id('ai-tool-mcp-check')).setValue(false);
      await wrapper.get(id('ai-tool-save')).trigger('click');
      await flushPromises();

      const [, sent] = CrmAiToolsAPI.update.mock.calls[0];
      expect(sent.mcp_tools).toEqual([
        { ...getOrder, input_schema: newSchema },
      ]);
      expect(sent).not.toHaveProperty('secret');
    });

    it('says why the server could not be listed', async () => {
      mocks.params = { toolId: '7' };
      CrmAiToolsAPI.get.mockResolvedValue(listOf([savedServer()]));
      CrmAiToolsAPI.show.mockResolvedValue({
        data: { payload: savedServer() },
      });
      CrmAiToolsAPI.discover.mockResolvedValue({
        data: {
          payload: { ok: false, status: 'protocol', latency_ms: 12, tools: [] },
        },
      });
      const wrapper = await mountForm();

      await wrapper.get(id('ai-tool-mcp-list')).trigger('click');
      await flushPromises();

      expect(wrapper.get(id('ai-tool-mcp-result')).text()).toContain(
        'CRM_AI_TOOLS.STATUSES.PROTOCOL'
      );
      expect(wrapper.findAll(id('ai-tool-mcp-row'))).toHaveLength(2);
    });
  });

  it('shows a server in the agent form', async () => {
    CrmAiToolsAPI.get.mockResolvedValue(listOf([savedServer()]));
    const wrapper = mount(AiAgentTools, {
      props: { modelValue: { tool_choices: [] }, fieldClass: '' },
      global: { stubs },
    });
    await flushPromises();

    expect(wrapper.find(id('ai-agent-tool-mcp')).exists()).toBe(true);
  });
});
