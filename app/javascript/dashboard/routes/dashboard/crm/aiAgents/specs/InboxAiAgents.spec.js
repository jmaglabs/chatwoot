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
  { id: 3, name: 'Recepção', routing_description: '', enabled: true },
  {
    id: 4,
    name: 'Financeiro',
    routing_description: 'Boletos e pagamentos',
    enabled: true,
  },
];
const routers = [
  { id: 3, name: 'Entrada', enabled: true, agent_names: ['Recepção', 'Ana'] },
];
const byAgent = { type: 'agent', id: 3 };
const byRouter = { type: 'router', id: 3 };

const answer = (changes = {}) => ({
  data: {
    payload: {
      reply_limit: 20,
      answered_by: byAgent,
      agents,
      routers,
      ...changes,
    },
  },
});

const mountPanel = async (props = {}) => {
  const wrapper = mount(InboxAiAgents, {
    props: { inboxId: '7', ...props },
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

// Agents first, then routers.
const radio = (wrapper, index) => wrapper.findAll('input[type="radio"]')[index];
const choose = async (wrapper, index) => {
  await radio(wrapper, index).setValue();
  await flushPromises();
};
const chosen = wrapper =>
  wrapper
    .findAll('input[type="radio"]')
    .map(item => item.element.checked)
    .indexOf(true);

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

  it('lists the agents and the routers of the account, with the one in use', async () => {
    const wrapper = await mountPanel();

    const rows = wrapper.findAll('[data-testid="inbox-ai-agent"]');
    expect(rows).toHaveLength(2);
    expect(rows[1].text()).toContain('Boletos e pagamentos');
    expect(wrapper.get('[data-testid="inbox-ai-router"]').text()).toContain(
      'CRM_AI_AGENTS.INBOX.ROUTER_AGENTS'
    );
    // An agent and a router may have the same id.
    expect(chosen(wrapper)).toBe(0);
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'crm_ai_agents_index',
      params: undefined,
      query: undefined,
    });
  });

  it('marks what is off, with a link to turn it on', async () => {
    InboxesAPI.getAiAgents.mockResolvedValue(
      answer({
        answered_by: byRouter,
        agents: [{ ...agents[0], enabled: false }, agents[1]],
        routers: [{ ...routers[0], enabled: false }],
      })
    );
    const wrapper = await mountPanel();

    expect(chosen(wrapper)).toBe(2);
    expect(wrapper.findAll('[data-testid="inbox-ai-off"]')).toHaveLength(2);
    const links = wrapper.findAllComponents('[data-testid="inbox-ai-turn-on"]');
    // Out of the label, so that a click does not choose it.
    expect(links.map(link => link.element.closest('label'))).toEqual([
      null,
      null,
    ]);
    expect(links.map(link => link.props('to'))).toMatchObject([
      { name: 'crm_ai_agents_edit', params: { agentId: 3 } },
      { name: 'crm_ai_routers_edit', params: { routerId: 3 } },
    ]);
  });

  it('changes who answers right away, always only one', async () => {
    InboxesAPI.updateAiAgents.mockResolvedValueOnce(
      answer({ answered_by: byRouter })
    );
    InboxesAPI.updateAiAgents.mockResolvedValueOnce(
      answer({ answered_by: { type: 'agent', id: 4 } })
    );
    const wrapper = await mountPanel();

    await choose(wrapper, 2);
    expect(InboxesAPI.updateAiAgents).toHaveBeenCalledWith('7', {
      answered_by: { type: 'router', id: 3 },
    });
    expect(chosen(wrapper)).toBe(2);

    await choose(wrapper, 1);
    expect(InboxesAPI.updateAiAgents).toHaveBeenLastCalledWith('7', {
      answered_by: { type: 'agent', id: 4 },
    });
    expect(chosen(wrapper)).toBe(1);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_AGENTS.INBOX.SAVED');
  });

  it('saves the reply limit of the inbox, from 1 to 200', async () => {
    InboxesAPI.updateAiAgents.mockResolvedValue(answer({ reply_limit: 15 }));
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

  it('keeps the limit that was typed when the choice changes', async () => {
    InboxesAPI.updateAiAgents.mockResolvedValue(
      answer({ answered_by: byRouter })
    );
    const wrapper = await mountPanel();
    await limit(wrapper).setValue('30');
    await choose(wrapper, 1);

    expect(limit(wrapper).element.value).toBe('30');
    expect(limitSave(wrapper).attributes('disabled')).toBeUndefined();
  });

  it('shows the server reason and keeps the choice when it is refused', async () => {
    InboxesAPI.updateAiAgents.mockRejectedValue({
      response: {
        data: { message: 'Esta caixa usa um robô externo.' },
      },
    });
    const wrapper = await mountPanel();

    await choose(wrapper, 1);

    expect(wrapper.get('[data-testid="inbox-ai-agents-error"]').text()).toBe(
      'Esta caixa usa um robô externo.'
    );
    expect(chosen(wrapper)).toBe(0);
  });

  it('hides the reply limit and "typing…" in a call inbox, where the agent talks', async () => {
    const wrapper = await mountPanel({ voice: true });

    expect(wrapper.findAll('[data-testid="inbox-ai-agent"]').length).toBe(2);
    expect(
      wrapper.find('[data-testid="inbox-ai-reply-limit-form"]').exists()
    ).toBe(false);
    expect(
      wrapper.find('[data-testid="inbox-ai-typing-indicator"]').exists()
    ).toBe(false);
  });

  it('shows an empty state when the account has no agents', async () => {
    InboxesAPI.getAiAgents.mockResolvedValue(
      answer({ agents: [], answered_by: null, routers: [] })
    );
    const wrapper = await mountPanel();

    expect(wrapper.find('[data-testid="inbox-ai-agents-empty"]').exists()).toBe(
      true
    );
    expect(wrapper.find('[data-testid="inbox-ai-reply-limit"]').exists()).toBe(
      false
    );
  });

  it('reports that someone answers and locks the list while a bot is in use', async () => {
    const wrapper = await mountPanel({ locked: true });

    expect(wrapper.emitted('linkedCount').at(-1)).toEqual([1]);
    expect(radio(wrapper, 0).element.disabled).toBe(true);
    expect(radio(wrapper, 2).element.disabled).toBe(true);
    expect(limit(wrapper).element.disabled).toBe(true);
  });

  it('leaves the inbox with nobody on request', async () => {
    InboxesAPI.updateAiAgents.mockResolvedValueOnce(
      answer({ answered_by: null })
    );
    const wrapper = await mountPanel();

    await expect(wrapper.vm.unlinkAll()).resolves.toBe(true);
    await flushPromises();
    expect(InboxesAPI.updateAiAgents).toHaveBeenCalledTimes(1);
    expect(InboxesAPI.updateAiAgents).toHaveBeenCalledWith('7', {
      answered_by: null,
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
  describe('"typing…" for the customer', () => {
    const typing = wrapper =>
      wrapper.find('[data-testid="inbox-ai-typing-indicator-input"]');

    it('is not offered where the provider cannot show it', async () => {
      const wrapper = await mountPanel();

      expect(typing(wrapper).exists()).toBe(false);
    });

    it('turns on and off right away, and says WhatsApp Cloud API marks as read', async () => {
      InboxesAPI.getAiAgents.mockResolvedValue(
        answer({
          typing_indicator: false,
          typing_indicator_supported: true,
          typing_indicator_marks_read: true,
        })
      );
      InboxesAPI.updateAiAgents.mockResolvedValueOnce(
        answer({ typing_indicator: true, typing_indicator_supported: true })
      );
      const wrapper = await mountPanel();
      const row = wrapper.get('[data-testid="inbox-ai-typing-indicator"]');

      expect(typing(wrapper).element.checked).toBe(false);
      expect(row.text()).toContain(
        'CRM_AI_AGENTS.INBOX.TYPING_INDICATOR_MARKS_READ'
      );

      await typing(wrapper).setValue(true);
      await flushPromises();

      expect(InboxesAPI.updateAiAgents).toHaveBeenCalledWith('7', {
        typing_indicator: true,
      });
      expect(mocks.alert).toHaveBeenCalledWith(
        'CRM_AI_AGENTS.INBOX.TYPING_INDICATOR_ON'
      );
      expect(typing(wrapper).element.checked).toBe(true);
      expect(
        wrapper.get('[data-testid="inbox-ai-typing-indicator"]').text()
      ).not.toContain('CRM_AI_AGENTS.INBOX.TYPING_INDICATOR_MARKS_READ');
    });

    it('goes back as it was when the server refuses', async () => {
      InboxesAPI.getAiAgents.mockResolvedValue(
        answer({ typing_indicator: false, typing_indicator_supported: true })
      );
      InboxesAPI.updateAiAgents.mockRejectedValueOnce({
        response: { data: { message: 'Esta caixa não consegue.' } },
      });
      const wrapper = await mountPanel();

      await typing(wrapper).setValue(true);
      await flushPromises();

      expect(typing(wrapper).element.checked).toBe(false);
      expect(
        wrapper.find('[data-testid="inbox-ai-agents-error"]').exists()
      ).toBe(true);
    });
  });
});
