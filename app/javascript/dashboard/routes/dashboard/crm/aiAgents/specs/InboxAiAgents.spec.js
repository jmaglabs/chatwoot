import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import InboxAiAgents from '../components/InboxAiAgents.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { get: vi.fn(), update: vi.fn() },
}));

const agents = [
  {
    id: 3,
    name: 'Recepção',
    role: 'triage',
    routing_description: '',
    inbox_ids: [7],
  },
  {
    id: 4,
    name: 'Financeiro',
    role: 'specialist',
    routing_description: 'Boletos e pagamentos',
    inbox_ids: [],
  },
];

const mountPanel = async (props = {}) => {
  const wrapper = mount(InboxAiAgents, {
    props: { inboxId: '7', ...props },
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

const checkbox = (wrapper, index) =>
  wrapper.findAll('[data-testid="inbox-ai-agent"]')[index].get('input');

describe('AI agents of an inbox', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAgentsAPI.get.mockResolvedValue({ data: { payload: agents } });
  });

  it('lists every agent of the account, checked where linked to this inbox', async () => {
    const wrapper = await mountPanel();
    const rows = wrapper.findAll('[data-testid="inbox-ai-agent"]');

    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('CRM_AI_AGENTS.ROLES.TRIAGE');
    expect(rows[1].text()).toContain('Boletos e pagamentos');
    expect(checkbox(wrapper, 0).element.checked).toBe(true);
    expect(checkbox(wrapper, 1).element.checked).toBe(false);
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'crm_ai_agents_index',
      params: undefined,
      query: undefined,
    });
  });

  it('marks the agents that are off: linked, but they do not answer', async () => {
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: {
        payload: [
          { ...agents[0], enabled: false },
          { ...agents[1], enabled: true },
        ],
      },
    });
    const wrapper = await mountPanel();
    const rows = wrapper.findAll('[data-testid="inbox-ai-agent"]');

    expect(rows[0].find('[data-testid="inbox-ai-agent-off"]').exists()).toBe(
      true
    );
    expect(rows[1].find('[data-testid="inbox-ai-agent-off"]').exists()).toBe(
      false
    );
  });

  it('links and unlinks an agent right away, keeping its other inboxes', async () => {
    CrmAiAgentsAPI.update.mockResolvedValueOnce({
      data: { payload: { ...agents[1], inbox_ids: [7] } },
    });
    CrmAiAgentsAPI.update.mockResolvedValueOnce({
      data: { payload: { ...agents[0], inbox_ids: [] } },
    });
    const wrapper = await mountPanel();

    await checkbox(wrapper, 1).setValue(true);
    await flushPromises();
    expect(CrmAiAgentsAPI.update).toHaveBeenCalledWith(4, { inbox_ids: [7] });
    expect(checkbox(wrapper, 1).element.checked).toBe(true);

    await checkbox(wrapper, 0).setValue(false);
    await flushPromises();
    expect(CrmAiAgentsAPI.update).toHaveBeenLastCalledWith(3, {
      inbox_ids: [],
    });
    expect(checkbox(wrapper, 0).element.checked).toBe(false);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.INBOX.SAVED');
  });

  it('shows the server reason when a link is refused', async () => {
    CrmAiAgentsAPI.update.mockRejectedValue({
      response: {
        data: { message: 'Esta caixa já tem um agente de triagem.' },
      },
    });
    const wrapper = await mountPanel();

    await checkbox(wrapper, 1).setValue(true);
    await flushPromises();

    expect(wrapper.get('[data-testid="inbox-ai-agents-error"]').text()).toBe(
      'Esta caixa já tem um agente de triagem.'
    );
    expect(checkbox(wrapper, 1).element.checked).toBe(false);
  });

  it('shows an empty state when the account has no agents', async () => {
    CrmAiAgentsAPI.get.mockResolvedValue({ data: { payload: [] } });
    const wrapper = await mountPanel();

    expect(wrapper.find('[data-testid="inbox-ai-agents-empty"]').exists()).toBe(
      true
    );
  });

  it('reports how many agents are linked and locks the list while a bot is in use', async () => {
    const wrapper = await mountPanel({ locked: true });

    expect(wrapper.emitted('linkedCount').at(-1)).toEqual([1]);
    expect(checkbox(wrapper, 0).element.disabled).toBe(true);
    expect(checkbox(wrapper, 1).element.disabled).toBe(true);
  });

  it('removes every internal agent from the inbox on request', async () => {
    CrmAiAgentsAPI.update.mockResolvedValueOnce({
      data: { payload: { ...agents[0], inbox_ids: [] } },
    });
    const wrapper = await mountPanel();

    await expect(wrapper.vm.unlinkAll()).resolves.toBe(true);
    await flushPromises();
    expect(CrmAiAgentsAPI.update).toHaveBeenCalledTimes(1);
    expect(CrmAiAgentsAPI.update).toHaveBeenCalledWith(3, { inbox_ids: [] });
    expect(wrapper.emitted('linkedCount').at(-1)).toEqual([0]);
  });

  it('tells when the list is ready, apart from when it failed', async () => {
    const wrapper = await mountPanel();
    expect(wrapper.emitted('loaded')).toEqual([[true]]);

    CrmAiAgentsAPI.get.mockRejectedValueOnce(new Error('offline'));
    await wrapper.vm.reload();
    expect(wrapper.emitted('loaded').at(-1)).toEqual([false]);
  });
});
