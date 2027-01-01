import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import en from 'dashboard/i18n/locale/en/crmAiCatalog.json';
import ptBR from 'dashboard/i18n/locale/pt_BR/crmAiCatalog.json';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmAiAgentStoreAPI from 'dashboard/api/crmAiAgentStore';
import CrmAiToolsAPI from 'dashboard/api/crmAiTools';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import AiOrgPage from '../pages/AiOrgPage.vue';
import IntegrationCatalog from '../components/IntegrationCatalog.vue';
import {
  MARKERS,
  SERVICES,
  connectionsOf,
  formForService,
  pendingMarker,
  serviceOfTool,
} from '../integrationCatalog';
import { areasOf, helpersOf } from '../orgHelpers';

withFullI18n('pt_BR');
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({
  push: vi.fn(),
  admin: { value: true },
}));

vi.mock('vue-router', () => ({ useRouter: () => ({ push: mocks.push }) }));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { computed } = await import('vue');
  return { useAdmin: () => ({ isAdmin: computed(() => mocks.admin.value) }) };
});
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/components-next/sidebar/provider', () => ({
  useRouteAccess: () => ({ isAllowed: () => true }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmAiAgentStore', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmAiTools', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmAiTeam', () => ({
  AiTeamAgentsAPI: { get: vi.fn() },
}));
vi.mock('dashboard/components-next/screenTabs/ScreenTabs.vue', () => ({
  default: { template: '<nav />' },
}));
vi.mock('../components/AgentWork.vue', () => ({
  default: {
    props: ['agent'],
    template: '<div data-testid="work">{{ agent.name }}</div>',
  },
}));
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title'],
    template: '<div><h1>{{ title }}</h1><slot /></div>',
  },
}));

const agent = (id, overrides = {}) => ({
  id,
  name: `Agente ${id}`,
  enabled: false,
  routing_description: '',
  consult_agent_ids: [],
  action_autonomy: 'ask',
  tool_choices: [],
  inboxes: [],
  ...overrides,
});

const tool = (overrides = {}) => ({
  id: 1,
  name: 'Consultar CEP',
  enabled: true,
  url: 'https://viacep.com.br/ws/{{cep}}/json/',
  agents: [{ id: 2, name: 'Agente 2' }],
  ...overrides,
});

const team = [
  { kind: 'coordinator', enabled: true, available: true, allowed: true },
  {
    kind: 'analyst',
    enabled: false,
    available: true,
    allowed: true,
    chat: true,
  },
  { kind: 'writer', enabled: false, available: false, allowed: true },
];

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

const mountPage = async () => {
  const wrapper = mount(AiOrgPage, {
    global: {
      stubs: { Spinner: true, RouterLink: { template: '<a><slot /></a>' } },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('Org chart', () => {
  beforeEach(() => {
    mocks.admin.value = true;
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: {
        payload: [
          agent(1, {
            enabled: true,
            consult_agent_ids: [2],
            inboxes: [{ id: 9 }],
            tool_choices: [{ tool_id: 1, mode: 'action' }],
            acts_on_other_systems: true,
          }),
          agent(2),
        ],
      },
    });
    CrmAiAgentStoreAPI.get.mockResolvedValue({
      data: { templates: [{ area: 'sales', agent: { id: 1 } }] },
    });
    AiTeamAgentsAPI.get.mockResolvedValue({ data: { payload: team } });
    CrmAiToolsAPI.get.mockResolvedValue({ data: { payload: [tool()] } });
  });

  it('shows the general agent, the areas, the helpers and who uses what', async () => {
    const wrapper = await mountPage();

    expect(find(wrapper, 'org-coordinator-state').text()).toBe('Ligado');
    expect(find(wrapper, 'org-coordinator-talk').exists()).toBe(true);
    const sales = find(wrapper, 'org-area-sales');
    expect(sales.text()).toContain('Agente 1');
    expect(find(wrapper, 'org-area-others').text()).toContain('Agente 2');
    expect(find(wrapper, 'org-area-marketing').exists()).toBe(false);
    expect(sales.find('[data-testid="org-agent-consults"]').text()).toContain(
      'Agente 2'
    );
    expect(sales.find('[data-testid="org-agent-autonomy"]').exists()).toBe(
      true
    );
    expect(find(wrapper, 'org-helper-analyst').exists()).toBe(true);
    expect(find(wrapper, 'org-helper-writer').exists()).toBe(false);
    // A helper that is off cannot be talked to.
    expect(find(wrapper, 'org-helper-talk').exists()).toBe(false);
    expect(find(wrapper, 'org-tool').text()).toContain('Agente 2');
  });

  it('talks with an agent and comes back, or opens it', async () => {
    const wrapper = await mountPage();

    await find(wrapper, 'org-agent-talk').trigger('click');
    expect(find(wrapper, 'work').text()).toBe('Agente 1');
    await find(wrapper, 'org-back').trigger('click');
    await find(wrapper, 'org-agent-open').trigger('click');

    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_ai_agents_edit',
      params: { agentId: 1 },
      query: undefined,
    });
  });

  it('does not read the integrations for who is not an administrator', async () => {
    mocks.admin.value = false;
    CrmAiToolsAPI.get.mockClear();
    const wrapper = await mountPage();

    expect(CrmAiToolsAPI.get).not.toHaveBeenCalled();
    expect(find(wrapper, 'org-integrations').exists()).toBe(false);
  });

  it('offers the store while there is no agent', async () => {
    CrmAiAgentsAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = await mountPage();

    expect(find(wrapper, 'org-empty').exists()).toBe(true);
  });

  it('groups by area and leaves the general agent out of the helpers', () => {
    expect(areasOf([agent(1)], []).map(area => area.id)).toEqual(['others']);
    expect(helpersOf(team).map(item => item.kind)).toEqual(['analyst']);
  });
});

describe('Integration catalog', () => {
  const t = key => key;

  it('fills a complete tool for every service, with its words', () => {
    SERVICES.forEach(service => {
      const form = formForService(t, service);
      const declared = form.parameters.map(item => item.name);
      const used = `${form.url} ${form.body_template}`.match(
        /(?<=\{\{)[a-z_]+(?=\}\})/g
      );
      // A GET sends the values not in the address as its query.
      const names = used || [];
      expect(declared).toEqual(expect.arrayContaining(names));
      if (service.method !== 'GET') expect(names).toEqual(declared);
      if (form.body_template) JSON.parse(form.body_template);
      [en, ptBR].forEach(locale => {
        const words = locale.CRM_AI_CATALOG;
        const own = words.SERVICES[service.key.toUpperCase()];
        expect(Object.keys(own).sort()).toEqual([
          'ABOUT',
          'KEY_HELP',
          'TOOL_DESCRIPTION',
          'TOOL_NAME',
        ]);
        declared.forEach(name =>
          expect(words.PARAMS[name.toUpperCase()]).toBeTruthy()
        );
      });
    });
  });

  it('knows which part still has to be changed', () => {
    const pending = SERVICES.map(service =>
      pendingMarker(formForService(t, service))
    ).filter(Boolean);
    expect(pending.sort()).toEqual(['BASE-ID', 'YOUR-COMPANY', 'YOUR-SENDER']);
    expect(MARKERS).toEqual(expect.arrayContaining(pending));
    expect(
      pendingMarker({ url: 'https://x.test/TABLE-NAME', body_template: '' })
    ).toBe('TABLE-NAME');
  });

  it('recognises a service by the host, never by a look-alike', () => {
    expect(
      serviceOfTool(tool({ url: 'https://acme.pipedrive.com/api' })).key
    ).toBe('pipedrive');
    expect(serviceOfTool(tool({ url: 'https://notslack.com/x' }))).toBeNull();
    expect(serviceOfTool(tool({ url: 'not a url' }))).toBeNull();
  });

  it('counts each agent once and ignores a tool turned off', () => {
    const found = connectionsOf([
      tool(),
      tool({ id: 2 }),
      tool({ id: 3, enabled: false, url: 'https://slack.com/api/x' }),
    ]);
    expect(Object.keys(found)).toEqual(['viacep']);
    expect(found.viacep.agents).toHaveLength(1);
  });

  it('marks the connected one and offers to connect the others', async () => {
    const wrapper = mount(IntegrationCatalog, { props: { tools: [tool()] } });
    const viacep = find(wrapper, 'catalog-viacep');

    expect(viacep.find('[data-testid="catalog-connected"]').exists()).toBe(
      true
    );
    expect(viacep.find('[data-testid="catalog-agents"]').text()).toContain(
      'Agente 2'
    );
    await find(wrapper, 'catalog-slack')
      .find('[data-testid="catalog-connect"]')
      .trigger('click');
    expect(wrapper.emitted('connect')).toEqual([['slack']]);
  });

  it('does not offer to connect when the account has no room', () => {
    const wrapper = mount(IntegrationCatalog, {
      props: { tools: [], isFull: true },
    });

    expect(
      find(wrapper, 'catalog-connect').attributes('disabled')
    ).toBeDefined();
  });
});
