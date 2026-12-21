import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import SupportCasesAPI from 'dashboard/api/supportCases';
import AttendanceHistory from '../AttendanceHistory.vue';

// The Histórico is the Auditoria > Histórico tab of Uso e auditoria da IA now
// (it was a tab of Atendimento). Same list, same filters.
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { getHandoffs: vi.fn(), getBudgetAlerts: vi.fn() },
}));
vi.mock('dashboard/api/supportCases', () => ({
  default: { list: vi.fn() },
}));

const released = (overrides = {}) => ({
  id: 11,
  reason: 'customer_asked',
  status: 'released',
  summary: 'Quer falar com vendas',
  pending_question: 'Tem o tamanho G?',
  agent_name: 'Luna',
  conversation_id: 42,
  contact_name: 'Maria',
  released_by_name: 'Ana',
  released_at: '2026-12-17T12:00:00Z',
  created_at: '2026-12-17T10:00:00Z',
  ...overrides,
});

const resolvedCase = (overrides = {}) => ({
  id: 7,
  title: 'Trocar o tamanho do pedido',
  status: 'resolved',
  pending_question: 'Dá para trocar o tamanho?',
  conversation_id: 50,
  resolved_at: '2026-12-17T13:00:00Z',
  created_at: '2026-12-17T11:00:00Z',
  ...overrides,
});

const mountHistory = async (props = {}) => {
  const wrapper = mount(AttendanceHistory, {
    props: { isAdmin: true, ...props },
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });
  await flushPromises();
  return wrapper;
};

const rowsOf = wrapper =>
  wrapper.findAll('[data-testid="attendance-history-row"]');

beforeEach(() => {
  vi.clearAllMocks();
  CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
    data: {
      payload: [
        released(),
        released({
          id: 12,
          conversation_id: 60,
          released_by_name: null,
          created_at: '2026-12-15T10:00:00Z',
        }),
      ],
    },
  });
  SupportCasesAPI.list.mockResolvedValue({
    data: { payload: [resolvedCase()], next_page: 2 },
  });
  CrmAiAgentsAPI.getBudgetAlerts.mockResolvedValue({ data: { payload: [] } });
});

describe('Histórico', () => {
  it('lists what was given back and the resolved cases, newest first, with links to the conversations', async () => {
    const wrapper = await mountHistory();

    expect(CrmAiAgentsAPI.getHandoffs).toHaveBeenCalledWith({
      status: ['released'],
    });
    expect(SupportCasesAPI.list).toHaveBeenCalledWith({
      status: ['resolved'],
      page: 1,
    });
    expect(CrmAiAgentsAPI.getBudgetAlerts).toHaveBeenCalledWith({
      status: 'released',
    });
    const rows = rowsOf(wrapper);
    expect(rows.map(item => item.attributes('data-kind'))).toEqual([
      'case',
      'handoff',
      'handoff',
    ]);
    expect(
      rows.map(item =>
        item.get('[data-testid="attendance-history-status"]').text()
      )
    ).toEqual([
      'CRM_ALERTS.CASE_RESOLVED',
      'CRM_ALERTS.GIVEN_BACK_BY',
      'CRM_ALERTS.GIVEN_BACK_ON_RESOLVE',
    ]);
    expect(
      rows[1]
        .getComponent('[data-testid="attendance-conversation"]')
        .props('to')
    ).toEqual({
      name: 'inbox_conversation',
      params: { conversation_id: 42 },
    });
    expect(wrapper.find('[data-testid="attendance-take"]').exists()).toBe(
      false
    );
  });

  it('does not say the AI passed on what a person took over', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [released({ reason: 'manual' })] },
    });
    const [, row] = rowsOf(await mountHistory());

    expect(row.text()).toContain('CRM_ATTENDANCE.CARD.WITH_TEAM');
    expect(row.text()).not.toContain('CRM_ALERTS.TYPES.HANDOFF');
  });

  it('shows only the kind picked in the Tipo filter', async () => {
    const wrapper = await mountHistory({ type: 'handoff' });

    expect(SupportCasesAPI.list).not.toHaveBeenCalled();
    expect(CrmAiAgentsAPI.getBudgetAlerts).not.toHaveBeenCalled();
    expect(rowsOf(wrapper).map(item => item.attributes('data-kind'))).toEqual([
      'handoff',
      'handoff',
    ]);

    await wrapper.setProps({ type: 'case' });
    await flushPromises();
    expect(rowsOf(wrapper).map(item => item.attributes('data-kind'))).toEqual([
      'case',
    ]);
  });

  it('loads more cases and keeps only one conversation when asked', async () => {
    SupportCasesAPI.list
      .mockResolvedValueOnce({ data: { payload: [], next_page: 2 } })
      .mockResolvedValueOnce({
        data: { payload: [resolvedCase({ id: 20 })], next_page: null },
      });
    const wrapper = await mountHistory({ conversationId: '42' });

    expect(SupportCasesAPI.list).toHaveBeenCalledWith({
      status: ['resolved'],
      page: 1,
      conversation_id: '42',
    });
    // Spending alerts are of the account, not of a conversation.
    expect(CrmAiAgentsAPI.getBudgetAlerts).not.toHaveBeenCalled();
    expect(rowsOf(wrapper)).toHaveLength(1);

    await wrapper.get('[data-testid="attendance-more-cases"]').trigger('click');
    await flushPromises();
    expect(SupportCasesAPI.list).toHaveBeenLastCalledWith({
      status: ['resolved'],
      page: 2,
      conversation_id: '42',
    });
    expect(rowsOf(wrapper)).toHaveLength(2);
    expect(wrapper.find('[data-testid="attendance-more-cases"]').exists()).toBe(
      false
    );
  });

  it('still shows the handoffs when cases are off for the account', async () => {
    SupportCasesAPI.list.mockRejectedValue({ response: { status: 403 } });
    const wrapper = await mountHistory();

    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(rowsOf(wrapper)).toHaveLength(2);
  });

  it('shows the empty state when nothing is over yet', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [], next_page: null },
    });
    const wrapper = await mountHistory();

    expect(wrapper.find('[data-testid="attendance-empty"]').exists()).toBe(
      true
    );
  });
});
