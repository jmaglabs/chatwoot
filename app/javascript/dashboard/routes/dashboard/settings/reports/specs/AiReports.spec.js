import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import AiReportsAPI from 'dashboard/api/aiReports';
import AiReports from '../AiReports.vue';

const denied = vi.hoisted(() => new Set());

vi.mock('dashboard/api/aiReports', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
vi.mock('shared/components/charts/BarChart.vue', () => ({
  default: {
    name: 'BarChart',
    props: ['data', 'ariaLabel'],
    template: '<div data-chart />',
  },
}));

withFullI18n('pt_BR');

// Fictitious numbers only.
const report = (overrides = {}) => ({
  days: 30,
  since: '2026-11-17T12:00:00Z',
  agents_count: 1,
  totals: {
    conversations: 12,
    replies: 30,
    resolved_without_human: 6,
    resolved_rate: 50,
    handoff_rate: 25,
  },
  handoffs: {
    total: 3,
    attended: 2,
    avg_time_to_attend: 3600,
    open_now: 1,
    by_reason: {
      requested_by_ai: 2,
      customer_asked: 1,
      ai_unavailable: 0,
      reply_limit: 0,
      manual: 0,
    },
  },
  actions: {
    move_card: 4,
    open_case: 1,
    start_followup: 2,
    cancel_followup: 0,
  },
  agents: [
    {
      id: 7,
      name: 'Assistente de vendas',
      conversations: 12,
      replies: 30,
      handoffs: 3,
      actions: 7,
    },
  ],
  daily: [
    { date: '2026-12-16', conversations: 5, replies: 12, handoffs: 1 },
    { date: '2026-12-17', conversations: 7, replies: 18, handoffs: 2 },
  ],
  ...overrides,
});

const mountPage = () =>
  mount(AiReports, {
    global: { stubs: { RouterLink: RouterLinkStub, BackButton: true } },
  });

describe('AI report', () => {
  beforeEach(() => {
    AiReportsAPI.get.mockReset();
    denied.clear();
  });

  it('shows what the AI handled, solved alone and passed to people', async () => {
    AiReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    expect(AiReportsAPI.get).toHaveBeenCalledWith(
      expect.objectContaining({ days: 30 }),
      expect.anything()
    );
    const totals = wrapper.find('[data-testid="ai-totals"]');
    expect(totals.find('[data-testid="stat-conversations"]').text()).toContain(
      '12'
    );
    expect(totals.find('[data-testid="stat-resolved"]').text()).toContain(
      '50% das conversas atendidas'
    );
    expect(totals.find('[data-testid="stat-handoff_rate"]').text()).toContain(
      '25%'
    );
    expect(wrapper.find('[data-testid="report-daily-legend"]').text()).toMatch(
      /Conversas.*Respostas.*Transferências/
    );
    expect(
      wrapper.findComponent({ name: 'BarChart' }).props('data').categories
    ).toEqual(['16/12', '17/12']);
  });

  it('lists handoffs by reason, skipping reasons with none, and flags open ones', async () => {
    AiReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    const handoffs = wrapper.find('[data-testid="ai-handoffs"]');
    expect(
      handoffs.find('[data-testid="stat-handoffs_wait"]').text()
    ).toContain('1 h');
    const open = handoffs.find('[data-testid="stat-handoffs_open"]');
    expect(open.text()).toContain('1');
    expect(open.html()).toContain('text-n-amber-11');
    const reasons = handoffs.findAll('[data-testid="breakdown-row"]');
    expect(reasons.map(row => row.text())).toEqual([
      expect.stringContaining('A IA não conseguiu ajudar'),
      expect.stringContaining('Cliente pediu uma pessoa'),
    ]);
  });

  it('counts the actions and names each AI agent', async () => {
    AiReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    const actions = wrapper.find('[data-testid="ai-actions"]');
    expect(
      actions.find('[data-testid="stat-action_move_card"]').text()
    ).toContain('4');
    expect(
      actions.find('[data-testid="stat-action_cancel_followup"]').text()
    ).toContain('0');
    expect(actions.text()).toContain(
      'Contadas desde que este relatório chegou'
    );
    expect(wrapper.text()).toContain('Assistente de vendas');
  });

  it('sends handoffs and cases to Atendimento', async () => {
    AiReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    const targets = wrapper
      .findAllComponents(RouterLinkStub)
      .map(item => item.props('to'));
    expect(targets).toContainEqual({
      name: 'crm_attendance',
      params: {},
      query: { tab: 'guidance', type: 'handoff' },
    });
    expect(targets).toContainEqual({
      name: 'crm_attendance',
      params: {},
      query: { tab: 'guidance', type: 'case' },
    });
    expect(targets.map(to => to.name)).not.toContain('crm_cases');
  });

  it('points to the AI agents when the account has none', async () => {
    AiReportsAPI.get.mockResolvedValue({
      data: report({ agents_count: 0, agents: [] }),
    });
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.text()).toContain('Nenhum agente de IA ainda');
    expect(wrapper.find('[data-testid="ai-totals"]').exists()).toBe(false);
    const link = wrapper
      .findAllComponents(RouterLinkStub)
      .find(item => item.props('to').name === 'crm_ai_agents_index');
    expect(link).toBeTruthy();
  });

  it('hides the old numbers and warns under the tabs when a new period fails', async () => {
    AiReportsAPI.get.mockResolvedValueOnce({ data: report() });
    const wrapper = mountPage();
    await flushPromises();

    AiReportsAPI.get.mockRejectedValueOnce(new Error('falhou'));
    const tab90 = wrapper
      .findAll('button')
      .find(button => button.text() === '90 dias');
    await tab90.trigger('click');
    await flushPromises();

    expect(AiReportsAPI.get).toHaveBeenLastCalledWith(
      expect.objectContaining({ days: 90 }),
      expect.anything()
    );
    expect(wrapper.find('[data-testid="ai-totals"]').exists()).toBe(false);
    const error = wrapper.find('[data-testid="report-load-error"]');
    expect(error.element.previousElementSibling.contains(tab90.element)).toBe(
      true
    );

    AiReportsAPI.get.mockResolvedValueOnce({ data: report({ days: 90 }) });
    await error.find('button').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-testid="report-load-error"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="ai-totals"]').exists()).toBe(true);
  });

  it('links to Atendimento only for who has that page', async () => {
    AiReportsAPI.get.mockResolvedValue({ data: report() });
    const wrapper = mountPage();
    await flushPromises();
    expect(wrapper.find('[data-testid="ai-open-alerts"]').exists()).toBe(true);

    denied.add('attendance_view');
    const limited = mountPage();
    await flushPromises();
    expect(limited.find('[data-testid="ai-open-alerts"]').exists()).toBe(false);
    expect(limited.find('[data-testid="ai-open-cases"]').exists()).toBe(false);
  });
});
