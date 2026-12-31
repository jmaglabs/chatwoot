import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { AiTeamActivitiesAPI } from 'dashboard/api/crmAiTeam';
import AiTeamActivityList from '../components/AiTeamActivityList.vue';

withFullI18n('pt_BR');

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params = {}) => ({
      name,
      params: { accountId: 2, ...params },
    }),
  }),
}));
vi.mock('dashboard/api/crmAiTeam', () => ({
  AiTeamActivitiesAPI: { list: vi.fn(), approve: vi.fn(), reject: vi.fn() },
}));

// Fictional companies only.
const proposalRow = (extra = {}) => ({
  id: 40,
  agent_kind: 'prospector',
  kind: 'proposal',
  status: 'proposed',
  summary: 'Achei 2 empresas: clínicas em Niterói',
  user: { id: 1, name: '[TESTE] Ana' },
  created_at: 1766361600,
  proposal: {
    query: 'clínicas em Niterói',
    count: 2,
    leads: [
      { name: '[TESTE] Clínica 1', phone: '+5521966777001' },
      { name: '[TESTE] Clínica 2', address: 'Rua A, 1' },
    ],
  },
  result: null,
  ...extra,
});

const mountList = async (rows, props = {}) => {
  AiTeamActivitiesAPI.list.mockResolvedValue({
    data: { payload: rows, next_page: null },
  });
  const wrapper = mount(AiTeamActivityList, {
    props,
    global: { stubs: { RouterLink: true } },
  });
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('AiTeamActivityList', () => {
  beforeEach(() => vi.clearAllMocks());

  it('asks for the agent and the situation chosen on the page', async () => {
    const wrapper = await mountList([], { agentKind: 'analyst' });
    expect(AiTeamActivitiesAPI.list).toHaveBeenLastCalledWith({
      agent_kind: 'analyst',
      status: undefined,
      page: 1,
    });

    await wrapper.setProps({ agentKind: '', status: 'proposed' });
    await flushPromises();
    expect(AiTeamActivitiesAPI.list).toHaveBeenLastCalledWith({
      agent_kind: undefined,
      status: 'proposed',
      page: 1,
    });
    expect(wrapper.text()).toContain('Nada registrado ainda.');
  });

  it('approves a proposal of the Prospector and shows what it created', async () => {
    AiTeamActivitiesAPI.approve.mockResolvedValue({
      data: proposalRow({
        status: 'approved',
        decided_by: { id: 1, name: '[TESTE] Ana' },
        result: { created: 2 },
      }),
    });
    const wrapper = await mountList([proposalRow()]);
    expect(byTestId(wrapper, 'ai-team-activity-approve').text()).toBe(
      'Criar os 2 leads'
    );

    await byTestId(wrapper, 'ai-team-activity-list').trigger('click');
    expect(wrapper.text()).toContain('[TESTE] Clínica 2');
    expect(wrapper.text()).toContain('Rua A, 1');

    await byTestId(wrapper, 'ai-team-activity-approve').trigger('click');
    await flushPromises();
    expect(AiTeamActivitiesAPI.approve).toHaveBeenCalledWith(40);
    expect(alert).toHaveBeenCalledWith('2 leads criados em Leads.');
    expect(byTestId(wrapper, 'ai-team-activity-approve').exists()).toBe(false);
    expect(byTestId(wrapper, 'ai-team-activity-created').text()).toBe(
      '2 leads criados.'
    );
    expect(wrapper.text()).toContain('decidido por [TESTE] Ana');
  });

  it('rejects a proposal', async () => {
    AiTeamActivitiesAPI.reject.mockResolvedValue({
      data: proposalRow({ status: 'rejected' }),
    });
    const wrapper = await mountList([proposalRow()]);

    await byTestId(wrapper, 'ai-team-activity-reject').trigger('click');
    await flushPromises();
    expect(AiTeamActivitiesAPI.reject).toHaveBeenCalledWith(40);
    expect(alert).toHaveBeenCalledWith('Proposta recusada.');
    expect(byTestId(wrapper, 'ai-team-activity-reject').exists()).toBe(false);
  });

  it('has no decision buttons on answers', async () => {
    const wrapper = await mountList([
      proposalRow({ kind: 'answer', status: 'done', proposal: null }),
    ]);
    expect(byTestId(wrapper, 'ai-team-activity-approve').exists()).toBe(false);
    expect(byTestId(wrapper, 'ai-team-activity-list').exists()).toBe(false);
  });

  it('shows the saved version of the Instruções personalizadas', async () => {
    const wrapper = await mountList([
      proposalRow({
        agent_kind: 'auditor',
        kind: 'settings',
        status: 'done',
        summary: 'Instruções personalizadas salvas',
        instructions: '[TESTE] Avalie a cordialidade com rigor.',
        proposal: null,
      }),
    ]);
    const row = byTestId(wrapper, 'ai-team-activity');
    expect(row.text()).toContain('Auditor');
    expect(row.text()).toContain('Configuração');
    expect(byTestId(wrapper, 'ai-team-activity-instructions').text()).toBe(
      '[TESTE] Avalie a cordialidade com rigor.'
    );
    expect(byTestId(wrapper, 'ai-team-activity-approve').exists()).toBe(false);
  });

  it('uses the button and the notice of the Qualificador', async () => {
    const row = proposalRow({
      agent_kind: 'qualifier',
      proposal: {
        approve_label: 'Enviar primeiro_contato para 1 lead',
        leads: [{ name: '[TESTE] Clínica 1', note: 'Nota 81/100 · Quente' }],
      },
    });
    AiTeamActivitiesAPI.approve.mockResolvedValue({
      data: {
        ...row,
        status: 'approved',
        result: { queued: 1, notice: '1 primeiro contato na fila.' },
      },
    });
    const wrapper = await mountList([row]);
    expect(byTestId(wrapper, 'ai-team-activity-approve').text()).toBe(
      'Enviar primeiro_contato para 1 lead'
    );

    await byTestId(wrapper, 'ai-team-activity-list').trigger('click');
    expect(wrapper.text()).toContain('Nota 81/100 · Quente');

    await byTestId(wrapper, 'ai-team-activity-approve').trigger('click');
    await flushPromises();
    expect(alert).toHaveBeenCalledWith('1 primeiro contato na fila.');
    expect(byTestId(wrapper, 'ai-team-activity-notice').text()).toBe(
      '1 primeiro contato na fila.'
    );
    expect(byTestId(wrapper, 'ai-team-activity-created').exists()).toBe(false);
  });
});
