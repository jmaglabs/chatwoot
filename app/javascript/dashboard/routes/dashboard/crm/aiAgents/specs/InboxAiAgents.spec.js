import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import InboxesAPI from 'dashboard/api/inboxes';
import InboxAiAgents from '../components/InboxAiAgents.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/inboxes', () => ({
  default: { getAiAgents: vi.fn(), updateAiAgents: vi.fn() },
}));

const agents = [
  {
    id: 3,
    name: 'Recepção',
    role: 'triage',
    routing_description: '',
    enabled: true,
    linked: true,
  },
  {
    id: 4,
    name: 'Financeiro',
    role: 'specialist',
    routing_description: 'Boletos e pagamentos',
    enabled: true,
    linked: false,
  },
];

const answer = (list = agents, limit = 20) => ({
  data: { payload: { reply_limit: limit, agents: list } },
});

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

const limit = wrapper => wrapper.get('[data-testid="inbox-ai-reply-limit"]');
const limitSave = wrapper =>
  wrapper.get('[data-testid="inbox-ai-reply-limit-save"]');
const saveLimit = async (wrapper, value) => {
  await limit(wrapper).setValue(value);
  await wrapper
    .get('[data-testid="inbox-ai-reply-limit-form"]')
    .trigger('submit');
  await flushPromises();
};

describe('AI agents of an inbox', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    InboxesAPI.getAiAgents.mockResolvedValue(answer());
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
    InboxesAPI.getAiAgents.mockResolvedValue(
      answer([{ ...agents[0], enabled: false }, agents[1]])
    );
    const wrapper = await mountPanel();
    const rows = wrapper.findAll('[data-testid="inbox-ai-agent"]');

    expect(rows[0].find('[data-testid="inbox-ai-agent-off"]').exists()).toBe(
      true
    );
    expect(rows[1].find('[data-testid="inbox-ai-agent-off"]').exists()).toBe(
      false
    );
    // One link, out of the label, so that it does not tick the agent.
    const links = wrapper.findAllComponents(
      '[data-testid="inbox-ai-agent-turn-on"]'
    );
    expect(links).toHaveLength(1);
    expect(links[0].element.closest('label')).toBe(null);
    expect(links[0].props('to')).toMatchObject({
      name: 'crm_ai_agents_edit',
      params: { agentId: 3 },
    });
  });

  it('links and unlinks an agent right away, sending only what changed', async () => {
    const both = [agents[0], { ...agents[1], linked: true }];
    InboxesAPI.updateAiAgents.mockResolvedValueOnce(answer(both));
    InboxesAPI.updateAiAgents.mockResolvedValueOnce(
      answer([{ ...agents[0], linked: false }, both[1]])
    );
    const wrapper = await mountPanel();

    await checkbox(wrapper, 1).setValue(true);
    await flushPromises();
    expect(InboxesAPI.updateAiAgents).toHaveBeenCalledWith('7', {
      add_agent_ids: [4],
    });
    expect(checkbox(wrapper, 1).element.checked).toBe(true);

    await checkbox(wrapper, 0).setValue(false);
    await flushPromises();
    expect(InboxesAPI.updateAiAgents).toHaveBeenLastCalledWith('7', {
      remove_agent_ids: [3],
    });
    expect(checkbox(wrapper, 0).element.checked).toBe(false);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.INBOX.SAVED');
  });

  it('saves the reply limit of the inbox, from 1 to 200', async () => {
    InboxesAPI.updateAiAgents.mockResolvedValue(answer(agents, 15));
    const wrapper = await mountPanel();
    expect(limit(wrapper).element.value).toBe('20');
    expect(limitSave(wrapper).attributes('disabled')).toBeDefined();

    await saveLimit(wrapper, '201');
    expect(wrapper.get('[data-testid="inbox-ai-agents-error"]').text()).toBe(
      'CRM_AI_AGENTS.INBOX.REPLY_LIMIT_INVALID'
    );
    await saveLimit(wrapper, '');
    expect(InboxesAPI.updateAiAgents).not.toHaveBeenCalled();

    await saveLimit(wrapper, '15');
    expect(InboxesAPI.updateAiAgents).toHaveBeenCalledWith('7', {
      reply_limit: 15,
    });
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_AI_AGENTS.INBOX.REPLY_LIMIT_SAVED'
    );
    expect(limitSave(wrapper).attributes('disabled')).toBeDefined();
    expect(wrapper.find('[data-testid="inbox-ai-agents-error"]').exists()).toBe(
      false
    );
  });

  it('keeps the limit that was typed when an agent changes', async () => {
    InboxesAPI.updateAiAgents.mockResolvedValue(
      answer([agents[0], { ...agents[1], linked: true }])
    );
    const wrapper = await mountPanel();
    await limit(wrapper).setValue('30');
    await checkbox(wrapper, 1).setValue(true);
    await flushPromises();

    expect(limit(wrapper).element.value).toBe('30');
    expect(limitSave(wrapper).attributes('disabled')).toBeUndefined();
  });

  it('shows the server reason when a link is refused', async () => {
    InboxesAPI.updateAiAgents.mockRejectedValue({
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
    InboxesAPI.getAiAgents.mockResolvedValue(answer([]));
    const wrapper = await mountPanel();

    expect(wrapper.find('[data-testid="inbox-ai-agents-empty"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-testid="inbox-ai-reply-limit"]').exists()).toBe(
      false
    );
  });

  it('reports how many agents are linked and locks the list while a bot is in use', async () => {
    const wrapper = await mountPanel({ locked: true });

    expect(wrapper.emitted('linkedCount').at(-1)).toEqual([1]);
    expect(checkbox(wrapper, 0).element.disabled).toBe(true);
    expect(checkbox(wrapper, 1).element.disabled).toBe(true);
    expect(limit(wrapper).element.disabled).toBe(true);
  });

  it('removes every internal agent from the inbox on request', async () => {
    InboxesAPI.updateAiAgents.mockResolvedValueOnce(
      answer([{ ...agents[0], linked: false }, agents[1]])
    );
    const wrapper = await mountPanel();

    await expect(wrapper.vm.unlinkAll()).resolves.toBe(true);
    await flushPromises();
    expect(InboxesAPI.updateAiAgents).toHaveBeenCalledTimes(1);
    expect(InboxesAPI.updateAiAgents).toHaveBeenCalledWith('7', {
      remove_agent_ids: [3],
    });
    expect(wrapper.emitted('linkedCount').at(-1)).toEqual([0]);
  });

  it('tells when the list is ready, apart from when it failed', async () => {
    const wrapper = await mountPanel();
    expect(wrapper.emitted('loaded')).toEqual([[true]]);

    InboxesAPI.getAiAgents.mockRejectedValueOnce(new Error('offline'));
    await wrapper.vm.reload();
    expect(wrapper.emitted('loaded').at(-1)).toEqual([false]);
  });
});
