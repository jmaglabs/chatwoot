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
  query: {},
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: mocks.params, query: mocks.query }),
  useRouter: () => ({ push: mocks.push, replace: mocks.replace }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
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
  },
}));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: { props: ['title'], template: '<h1>{{ title }}</h1>' },
}));

const id = name => `[data-testid="${name}"]`;
const stubs = { RouterLink: RouterLinkStub, Spinner: true };

const savedTool = (overrides = {}) => ({
  id: 7,
  name: 'Consultar pedido',
  description: 'Busca o pedido pelo número.',
  enabled: true,
  http_method: 'GET',
  url: 'https://api.example.com/pedidos/{{pedido_id}}',
  auth_type: 'bearer',
  auth_header_name: null,
  parameters: [
    {
      name: 'pedido_id',
      type: 'string',
      required: true,
      description: 'Número',
    },
  ],
  body_template: '',
  secret_hint: 'cdef',
  has_secret: true,
  ai_name: 'tool_7_consultar_pedido',
  agents: [{ id: 3, name: 'Luna', mode: 'read' }],
  ...overrides,
});

const listOf = (payload, meta = {}) => ({
  data: {
    payload,
    meta: { max_tools: 30, encryption_available: true, ...meta },
  },
});

describe('Tools of other systems', () => {
  beforeEach(() => {
    mocks.params = {};
    mocks.query = {};
  });

  describe('list', () => {
    const mountList = async () => {
      const wrapper = mount(AiToolsIndexPage, { global: { stubs } });
      await flushPromises();
      return wrapper;
    };

    it('shows each tool with its address and agents', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(
        listOf([savedTool(), savedTool({ id: 8, enabled: false, agents: [] })])
      );
      const wrapper = await mountList();

      const rows = wrapper.findAll(id('ai-tool-row'));
      expect(rows).toHaveLength(2);
      expect(rows[0].get(id('ai-tool-address')).text()).toBe(
        'GET https://api.example.com/pedidos/{{pedido_id}}'
      );
      expect(rows[0].find(id('ai-tool-off')).exists()).toBe(false);
      expect(rows[1].find(id('ai-tool-off')).exists()).toBe(true);
      expect(wrapper.find(id('ai-tools-no-encryption')).exists()).toBe(false);
    });

    it('shows the empty state and the encryption warning', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(
        listOf([], { encryption_available: false })
      );
      const wrapper = await mountList();

      expect(wrapper.find(id('ai-tools-empty')).exists()).toBe(true);
      expect(wrapper.find(id('ai-tools-no-encryption')).exists()).toBe(true);
    });

    it('opens a new tool filled for a service of the catalog', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(listOf([savedTool()]));
      const wrapper = await mountList();

      await wrapper
        .get(id('catalog-viacep'))
        .get(id('catalog-connect'))
        .trigger('click');

      expect(mocks.push).toHaveBeenCalledWith({
        name: 'crm_ai_tools_new',
        params: {},
        query: { service: 'viacep' },
      });
    });

    it('turns a tool off', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(listOf([savedTool()]));
      CrmAiToolsAPI.update.mockResolvedValue({
        data: { payload: savedTool({ enabled: false }) },
      });
      const wrapper = await mountList();

      await wrapper.get(id('ai-tool-enabled')).trigger('click');
      await flushPromises();

      expect(CrmAiToolsAPI.update).toHaveBeenCalledWith(7, { enabled: false });
      expect(wrapper.find(id('ai-tool-off')).exists()).toBe(true);
    });

    it('deletes a tool only after the confirmation', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(listOf([savedTool()]));
      CrmAiToolsAPI.delete.mockResolvedValue({});
      const wrapper = await mountList();

      await wrapper.get(id('ai-tool-delete')).trigger('click');
      expect(CrmAiToolsAPI.delete).not.toHaveBeenCalled();
      expect(wrapper.text()).toContain('CRM_AI_TOOLS.LIST.IN_USE');

      await wrapper.get(id('ai-tool-confirm-delete')).trigger('click');
      await flushPromises();

      expect(CrmAiToolsAPI.delete).toHaveBeenCalledWith(7);
      expect(wrapper.findAll(id('ai-tool-row'))).toHaveLength(0);
    });
  });

  describe('form', () => {
    const mountForm = async () => {
      const wrapper = mount(AiToolFormPage, { global: { stubs } });
      await flushPromises();
      return wrapper;
    };

    it('creates a tool and opens it', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(listOf([]));
      CrmAiToolsAPI.create.mockResolvedValue({
        data: { payload: savedTool() },
      });
      const wrapper = await mountForm();

      await wrapper.get(id('ai-tool-name')).setValue('Consultar pedido');
      await wrapper
        .get(id('ai-tool-description'))
        .setValue('Busca o pedido pelo número.');
      await wrapper
        .get(id('ai-tool-url'))
        .setValue('https://api.example.com/pedidos');
      await wrapper.get(id('ai-tool-secret')).setValue('segredo-ficticio');
      await wrapper.get(id('ai-tool-save')).trigger('click');
      await flushPromises();

      expect(CrmAiToolsAPI.create).toHaveBeenCalledWith(
        expect.objectContaining({
          name: 'Consultar pedido',
          url: 'https://api.example.com/pedidos',
          auth_type: 'bearer',
          secret: 'segredo-ficticio',
        })
      );
      expect(mocks.replace).toHaveBeenCalledWith({
        name: 'crm_ai_tools_edit',
        params: { toolId: 7 },
      });
    });

    it('says what is missing and does not save', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(listOf([]));
      const wrapper = await mountForm();

      await wrapper.get(id('ai-tool-name')).setValue('Pedido');
      await wrapper.get(id('ai-tool-save')).trigger('click');

      expect(wrapper.get(id('ai-tool-error')).text()).toBe(
        'CRM_AI_TOOLS.FORM.ERRORS.DESCRIPTION'
      );
      expect(CrmAiToolsAPI.create).not.toHaveBeenCalled();
    });

    it('starts filled for the service and asks to change its marker', async () => {
      mocks.query = { service: 'airtable' };
      CrmAiToolsAPI.get.mockResolvedValue(listOf([]));
      const wrapper = await mountForm();

      expect(wrapper.find(id('ai-tool-service')).exists()).toBe(true);
      expect(wrapper.find(id('ai-tool-service-sends')).exists()).toBe(false);
      expect(wrapper.get(id('ai-tool-url')).element.value).toBe(
        'https://api.airtable.com/v0/BASE-ID/TABLE-NAME'
      );
      // No test call while the address has a part to change.
      expect(wrapper.get(id('ai-tool-test-run')).element.disabled).toBe(true);
      expect(wrapper.find(id('ai-tool-test-marker')).exists()).toBe(true);
      await wrapper.get(id('ai-tool-secret')).setValue('segredo-ficticio');
      await wrapper.get(id('ai-tool-save')).trigger('click');

      expect(wrapper.get(id('ai-tool-error')).text()).toBe(
        'CRM_AI_CATALOG.CHANGE_MARKER'
      );
      expect(CrmAiToolsAPI.create).not.toHaveBeenCalled();
    });

    it('warns when the service sends something', async () => {
      mocks.query = { service: 'slack' };
      CrmAiToolsAPI.get.mockResolvedValue(listOf([]));
      const wrapper = await mountForm();

      expect(wrapper.find(id('ai-tool-service-sends')).exists()).toBe(true);
    });

    it('keeps the saved secret when the field stays blank', async () => {
      mocks.params = { toolId: '7' };
      CrmAiToolsAPI.get.mockResolvedValue(listOf([savedTool()]));
      CrmAiToolsAPI.show.mockResolvedValue({ data: { payload: savedTool() } });
      CrmAiToolsAPI.update.mockResolvedValue({
        data: { payload: savedTool({ name: 'Pedido' }) },
      });
      const wrapper = await mountForm();

      expect(wrapper.get(id('ai-tool-secret')).element.value).toBe('');
      expect(wrapper.find(id('ai-tool-secret-saved')).exists()).toBe(true);
      expect(wrapper.find(id('ai-tool-used-by')).exists()).toBe(true);
      expect(
        wrapper.get(id('ai-tool-save')).attributes('disabled')
      ).toBeDefined();

      await wrapper.get(id('ai-tool-name')).setValue('Pedido');
      await wrapper.get(id('ai-tool-save')).trigger('click');
      await flushPromises();

      const [toolId, sent] = CrmAiToolsAPI.update.mock.calls[0];
      expect(toolId).toBe('7');
      expect(sent.name).toBe('Pedido');
      expect(sent).not.toHaveProperty('secret');
      expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_TOOLS.FORM.SAVED');
    });

    it('asks for a new secret when the kind of authentication changes', async () => {
      mocks.params = { toolId: '7' };
      CrmAiToolsAPI.get.mockResolvedValue(listOf([savedTool()]));
      CrmAiToolsAPI.show.mockResolvedValue({ data: { payload: savedTool() } });
      const wrapper = await mountForm();

      await wrapper.get(id('ai-tool-auth')).setValue('header');
      await wrapper.get(id('ai-tool-header')).setValue('X-Api-Key');
      expect(wrapper.find(id('ai-tool-secret-saved')).exists()).toBe(false);

      await wrapper.get(id('ai-tool-save')).trigger('click');
      expect(wrapper.get(id('ai-tool-error')).text()).toBe(
        'CRM_AI_TOOLS.FORM.ERRORS.SECRET'
      );
      expect(CrmAiToolsAPI.update).not.toHaveBeenCalled();
    });

    it('tests the tool on the screen with the example values', async () => {
      mocks.params = { toolId: '7' };
      CrmAiToolsAPI.get.mockResolvedValue(listOf([savedTool()]));
      CrmAiToolsAPI.show.mockResolvedValue({ data: { payload: savedTool() } });
      CrmAiToolsAPI.test.mockResolvedValue({
        data: {
          payload: {
            ok: true,
            status: 'ok',
            http_status: 200,
            latency_ms: 85,
            content_type: 'application/json',
            preview: '{"status": "enviado"}',
            missing: [],
          },
        },
      });
      const wrapper = await mountForm();

      expect(wrapper.find(id('ai-tool-test-warning')).exists()).toBe(false);
      await wrapper.get(id('ai-tool-test-value')).setValue('42');
      await wrapper.get(id('ai-tool-test-run')).trigger('click');
      await flushPromises();

      expect(CrmAiToolsAPI.test).toHaveBeenCalledWith(
        expect.objectContaining({
          id: 7,
          url: 'https://api.example.com/pedidos/{{pedido_id}}',
          arguments: { pedido_id: '42' },
        })
      );
      expect(CrmAiToolsAPI.test.mock.calls[0][0]).not.toHaveProperty('secret');
      const result = wrapper.get(id('ai-tool-test-result')).text();
      expect(result).toContain('CRM_AI_TOOLS.STATUSES.OK');
      expect(wrapper.get(id('ai-tool-test-preview')).text()).toBe(
        '{"status": "enviado"}'
      );
    });

    it('warns that a test of a method that changes data is real', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(listOf([]));
      const wrapper = await mountForm();

      await wrapper.get(id('ai-tool-method')).setValue('POST');

      expect(wrapper.find(id('ai-tool-test-warning')).exists()).toBe(true);
      expect(wrapper.find(id('ai-tool-body')).exists()).toBe(true);
    });
  });

  describe('in the agent form', () => {
    const mountChoices = async (choices = []) => {
      const form = ref({ tool_choices: choices });
      const wrapper = mount(AiAgentTools, {
        props: {
          modelValue: form.value,
          'onUpdate:modelValue': value => {
            form.value = value;
          },
          fieldClass: '',
        },
        global: { stubs },
      });
      await flushPromises();
      return { wrapper, form };
    };

    it('adds a tool as "só consulta" and changes its mode', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(
        listOf([savedTool(), savedTool({ id: 8, enabled: false })])
      );
      const { wrapper, form } = await mountChoices();

      const rows = wrapper.findAll(id('ai-agent-tool'));
      expect(rows).toHaveLength(2);
      expect(rows[1].find(id('ai-agent-tool-off')).exists()).toBe(true);

      await rows[0].get('input[type="checkbox"]').setValue(true);
      expect(form.value.tool_choices).toEqual([{ tool_id: 7, mode: 'read' }]);

      await wrapper.get(id('ai-agent-tool-mode')).setValue('action');
      expect(form.value.tool_choices).toEqual([{ tool_id: 7, mode: 'action' }]);

      await rows[0].get('input[type="checkbox"]').setValue(false);
      expect(form.value.tool_choices).toEqual([]);
    });

    it('adds a request that may send something as an action', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(
        listOf([savedTool({ http_method: 'POST' })])
      );
      const { wrapper, form } = await mountChoices();

      await wrapper.get('input[type="checkbox"]').setValue(true);
      expect(form.value.tool_choices).toEqual([{ tool_id: 7, mode: 'action' }]);
    });

    it('stops at the limit of tools of one agent', async () => {
      const tools = Array.from({ length: 11 }, (_, index) =>
        savedTool({ id: index + 1 })
      );
      CrmAiToolsAPI.get.mockResolvedValue(listOf(tools));
      const choices = tools
        .slice(0, 10)
        .map(tool => ({ tool_id: tool.id, mode: 'read' }));
      const { wrapper } = await mountChoices(choices);

      const last = wrapper.findAll(id('ai-agent-tool'))[10];
      expect(
        last.get('input[type="checkbox"]').attributes('disabled')
      ).toBeDefined();
    });

    it('shows the empty state with the way to create one', async () => {
      CrmAiToolsAPI.get.mockResolvedValue(listOf([]));
      const { wrapper } = await mountChoices();

      expect(wrapper.find(id('ai-agent-tools-empty')).exists()).toBe(true);
      expect(wrapper.getComponent(RouterLinkStub).props('to')).toEqual({
        name: 'crm_ai_tools_index',
        params: undefined,
      });
    });
  });
});
