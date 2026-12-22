import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import {
  AiTeamAgentsAPI,
  AiTeamSchedulesAPI,
  AiTeamThreadsAPI,
} from 'dashboard/api/crmAiTeam';
import AiTeamChat from '../components/AiTeamChat.vue';

withFullI18n('pt_BR');

const push = vi.fn();
vi.mock('vue-router', () => ({ useRouter: () => ({ push }) }));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: 2, ...params },
    }),
  }),
}));
vi.mock('dashboard/api/crmAiTeam', () => ({
  AiTeamAgentsAPI: { get: vi.fn() },
  AiTeamThreadsAPI: { show: vi.fn(), create: vi.fn(), ask: vi.fn() },
  AiTeamSchedulesAPI: { create: vi.fn() },
}));

const analyst = (extra = {}) => ({
  kind: 'analyst',
  available: true,
  enabled: true,
  allowed: true,
  ...extra,
});

const answer = {
  id: 11,
  messages: [
    { id: 1, role: 'user', content: 'Como foi a semana?' },
    {
      id: 2,
      role: 'assistant',
      agent_kind: 'analyst',
      status: 'blocked',
      content: '**Resumo**: 12 conversas',
      actions: [
        { type: 'link', label: 'Abrir relatórios', route: 'reports' },
        {
          type: 'schedule',
          label: 'Agendar todo dia às 8h',
          agent_kind: 'analyst',
          prompt: 'Como foi a semana?',
          hour: 8,
        },
        { type: 'unknown', label: 'Nada' },
      ],
    },
  ],
};

const mountChat = async (props = {}, agents = [analyst()]) => {
  AiTeamAgentsAPI.get.mockResolvedValue({
    data: { payload: agents, ai_ready: false },
  });
  const wrapper = mount(AiTeamChat, {
    props,
    global: {
      directives: {
        dompurifyHtml: (el, binding) => {
          el.innerHTML = binding.value;
        },
      },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('AiTeamChat', () => {
  beforeEach(() => vi.clearAllMocks());

  it('starts a chat with the first question and shows the answer and its buttons', async () => {
    AiTeamThreadsAPI.create.mockResolvedValue({ data: answer });
    const wrapper = await mountChat();
    expect(wrapper.find('[data-testid="ai-team-welcome"]').exists()).toBe(true);
    expect(wrapper.find('[data-testid="ai-team-not-ready"]').exists()).toBe(
      true
    );

    await wrapper.find('textarea').setValue('Como foi a semana?');
    await wrapper.find('[data-testid="ai-team-send"]').trigger('click');
    await flushPromises();

    expect(AiTeamThreadsAPI.create).toHaveBeenCalledWith({
      content: 'Como foi a semana?',
      agent_kind: undefined,
    });
    expect(wrapper.emitted('thread')[0][0].id).toBe(11);
    const reply = wrapper.find('[data-testid="ai-team-message-assistant"]');
    expect(reply.text()).toContain('Analista');
    expect(reply.text()).toContain('Resposta sem análise da IA');
    expect(reply.html()).toContain('<strong>Resumo</strong>');
    // Only the buttons the screen knows.
    expect(
      wrapper.findAll('[data-testid^="ai-team-action-"]').map(b => b.text())
    ).toEqual(['Abrir relatórios', 'Agendar todo dia às 8h']);
  });

  it('opens the link and schedules from the buttons', async () => {
    AiTeamThreadsAPI.show.mockResolvedValue({ data: answer });
    AiTeamSchedulesAPI.create.mockResolvedValue({
      data: { id: 5, hour: 8 },
    });
    const wrapper = await mountChat({ threadId: 11 });
    expect(AiTeamThreadsAPI.show).toHaveBeenCalledWith(11);

    await wrapper.find('[data-testid="ai-team-action-link"]').trigger('click');
    expect(push).toHaveBeenCalledWith({
      name: 'reports',
      params: { accountId: 2 },
    });

    await wrapper
      .find('[data-testid="ai-team-action-schedule"]')
      .trigger('click');
    await flushPromises();
    expect(AiTeamSchedulesAPI.create).toHaveBeenCalledWith({
      agent_kind: 'analyst',
      prompt: 'Como foi a semana?',
      hour: 8,
      thread_id: 11,
    });
    expect(wrapper.emitted('scheduled')[0][0].id).toBe(5);
  });

  it('asks on an open chat and keeps the question when it fails', async () => {
    AiTeamThreadsAPI.show.mockResolvedValue({ data: { id: 11, messages: [] } });
    AiTeamThreadsAPI.ask.mockRejectedValue(new Error('boom'));
    const wrapper = await mountChat({ threadId: 11 });
    await wrapper.find('textarea').setValue('Leads de ontem');
    await wrapper.find('textarea').trigger('keydown', { key: 'Enter' });
    await flushPromises();
    expect(AiTeamThreadsAPI.ask).toHaveBeenCalledWith(11, {
      content: 'Leads de ontem',
      agent_kind: undefined,
    });
    expect(wrapper.find('textarea').element.value).toBe('Leads de ontem');
    expect(
      wrapper.findAll('[data-testid="ai-team-message-user"]')
    ).toHaveLength(0);
  });

  it('tells who has no agent that their role does not allow it', async () => {
    const wrapper = await mountChat({}, [analyst({ allowed: false })]);
    expect(wrapper.find('[data-testid="ai-team-no-agents"]').exists()).toBe(
      true
    );
    expect(wrapper.find('textarea').attributes('disabled')).toBeDefined();
  });
});
