import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmAiEvolutionAPI from 'dashboard/api/crmAiEvolution';
import CrmAiEvolutionPage from '../CrmAiEvolutionPage.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAiEvolution', () => ({ default: { show: vi.fn() } }));
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<main><h1>{{ title }}</h1><slot name="tabs" /><slot name="actions" /><slot /></main>',
  },
}));
vi.mock('dashboard/components-next/tabbar/TabBar.vue', () => ({
  default: {
    props: ['tabs', 'initialActiveTab'],
    emits: ['tabChanged'],
    template:
      '<nav><button v-for="tab in tabs" :key="tab.key" :data-testid="\'tab-\' + tab.key" @click="$emit(\'tabChanged\', tab)">{{ tab.label }}</button></nav>',
  },
}));

const reasons = (counts = {}) => ({
  requested_by_ai: 0,
  customer_asked: 0,
  ai_unavailable: 0,
  reply_limit: 0,
  manual: 0,
  ...counts,
});

const metrics = (values = {}) => ({
  replies: 0,
  errors: 0,
  blocked: 0,
  handoffs: 0,
  handoffs_by_reason: reasons(),
  ...values,
});

const answer = (data = {}) => ({
  data: {
    period: {
      days: 30,
      from: '2026-11-17T12:00:00Z',
      to: '2026-12-17T12:00:00Z',
    },
    agents: [],
    failures: [],
    errors_by_code: [],
    ...data,
  },
});

const fullAnswer = () =>
  answer({
    agents: [
      {
        id: 1,
        name: 'Assistente de vendas',
        current: metrics({
          replies: 10,
          errors: 1,
          handoffs: 3,
          handoffs_by_reason: reasons({ customer_asked: 2, reply_limit: 1 }),
        }),
        previous: metrics({ replies: 7, errors: 3, handoffs: 3 }),
      },
      {
        id: 2,
        name: 'Financeiro',
        current: metrics(),
        previous: metrics(),
      },
    ],
    failures: [
      {
        kind: 'error',
        feature: 'agent',
        error_code: 'timeout',
        agent_name: 'Assistente de vendas',
        conversation_display_id: null,
        created_at: '2026-12-17T10:00:00Z',
      },
      {
        kind: 'handoff',
        reason: 'customer_asked',
        agent_name: 'Assistente de vendas',
        conversation_display_id: 42,
        summary: 'Cliente quer falar com o financeiro',
        created_at: '2026-12-16T10:00:00Z',
      },
    ],
    errors_by_code: [
      { feature: 'agent', error_code: 'timeout', count: 4 },
      { feature: 'classify_reply', error_code: 'novo_codigo', count: 1 },
    ],
  });

const mountPage = () =>
  mount(CrmAiEvolutionPage, {
    global: { stubs: { RouterLink: RouterLinkStub, Spinner: true } },
  });

const byTestId = (wrapper, id) => wrapper.findAll(`[data-testid="${id}"]`);

describe('CrmAiEvolutionPage', () => {
  beforeEach(() => {
    CrmAiEvolutionAPI.show.mockReset();
  });

  it('loads 30 days by default and links to the AI call history', async () => {
    CrmAiEvolutionAPI.show.mockResolvedValue(fullAnswer());
    const wrapper = mountPage();
    await flushPromises();

    expect(CrmAiEvolutionAPI.show).toHaveBeenCalledWith({ days: 30 });
    expect(wrapper.text()).toContain('Evolução da IA');
    expect(wrapper.text()).toContain(
      'Últimos 30 dias comparados com os 30 dias anteriores.'
    );
    const history = wrapper
      .findAllComponents(RouterLinkStub)
      .find(link => link.text() === 'Ver histórico de chamadas da IA');
    expect(history.props('to')).toEqual({
      name: 'crm_ai_agents_index',
      params: {},
      query: { tab: 'costs' },
    });
  });

  it('shows each agent with the change against the previous period', async () => {
    CrmAiEvolutionAPI.show.mockResolvedValue(fullAnswer());
    const wrapper = mountPage();
    await flushPromises();

    const [sales, finance] = byTestId(wrapper, 'crm-ai-evolution-agent');
    const metric = name =>
      sales.find(`[data-testid="crm-ai-evolution-metric-${name}"]`).text();
    expect(sales.text()).toContain('Assistente de vendas');
    expect(metric('replies')).toContain('Respostas');
    expect(metric('replies')).toContain('+3 vs período anterior');
    expect(metric('errors')).toContain('-2 vs período anterior');
    expect(metric('handoffs')).toContain('Igual ao período anterior');
    expect(
      sales
        .findAll('[data-testid="crm-ai-evolution-reason"]')
        .map(r => r.text())
    ).toEqual([
      expect.stringContaining('Cliente pediu uma pessoa'),
      expect.stringContaining('Limite de respostas atingido'),
    ]);
    expect(finance.text()).toContain('Financeiro');
  });

  it('lists where the AI failed, errors in red and handoffs in amber', async () => {
    CrmAiEvolutionAPI.show.mockResolvedValue(fullAnswer());
    const wrapper = mountPage();
    await flushPromises();

    const [error, handoff] = byTestId(wrapper, 'crm-ai-evolution-failure');
    const title = row =>
      row.find('[data-testid="crm-ai-evolution-failure-title"]');
    expect(title(error).text()).toBe(
      'Erro em Agente de IA · O provedor demorou demais'
    );
    expect(title(error).classes()).toContain('text-n-ruby-11');
    expect(error.text()).toContain('Conversa apagada');
    expect(error.findComponent(RouterLinkStub).exists()).toBe(false);

    expect(title(handoff).text()).toBe('Cliente pediu uma pessoa');
    expect(title(handoff).classes()).toContain('text-n-amber-11');
    expect(handoff.text()).toContain('Cliente quer falar com o financeiro');
    expect(handoff.text()).toContain('Assistente de vendas');
    const link = handoff.findComponent(RouterLinkStub);
    expect(link.text()).toBe('Abrir conversa #42');
    expect(link.props('to')).toEqual({
      name: 'inbox_conversation',
      params: { conversation_id: 42 },
      query: undefined,
    });
  });

  it('counts the errors by type, with unknown codes as is', async () => {
    CrmAiEvolutionAPI.show.mockResolvedValue(fullAnswer());
    const wrapper = mountPage();
    await flushPromises();

    const rows = byTestId(wrapper, 'crm-ai-evolution-error-code').map(row =>
      row.text()
    );
    expect(rows[0]).toContain('Agente de IA · O provedor demorou demais');
    expect(rows[0]).toContain('4');
    expect(rows[1]).toContain('Classificação de resposta · Erro: novo_codigo');
  });

  it('changes the period and ignores the answer of the old one', async () => {
    let answerOld;
    CrmAiEvolutionAPI.show
      .mockReturnValueOnce(
        new Promise(resolve => {
          answerOld = resolve;
        })
      )
      .mockResolvedValueOnce(
        answer({
          period: { days: 7 },
          agents: [
            {
              id: 3,
              name: 'Agente novo',
              current: metrics(),
              previous: metrics(),
            },
          ],
        })
      );
    const wrapper = mountPage();

    await wrapper.find('[data-testid="tab-7"]').trigger('click');
    await flushPromises();
    answerOld(fullAnswer());
    await flushPromises();

    expect(CrmAiEvolutionAPI.show).toHaveBeenLastCalledWith({ days: 7 });
    const names = byTestId(wrapper, 'crm-ai-evolution-agent').map(row =>
      row.text()
    );
    expect(names).toHaveLength(1);
    expect(names[0]).toContain('Agente novo');
  });

  it('shows the empty state when there is nothing yet', async () => {
    CrmAiEvolutionAPI.show.mockResolvedValue(answer());
    const wrapper = mountPage();
    await flushPromises();

    expect(
      wrapper.find('[data-testid="crm-ai-evolution-empty"]').exists()
    ).toBe(true);
  });

  it('says when an agent had no failure in the period', async () => {
    CrmAiEvolutionAPI.show.mockResolvedValue(
      answer({
        agents: [
          {
            id: 1,
            name: 'Assistente',
            current: metrics({ replies: 2 }),
            previous: metrics(),
          },
        ],
      })
    );
    const wrapper = mountPage();
    await flushPromises();

    expect(
      wrapper.find('[data-testid="crm-ai-evolution-no-failures"]').text()
    ).toBe('Nenhuma falha neste período.');
    expect(wrapper.text()).toContain('Nenhum erro neste período.');
  });

  it('shows the error with a retry', async () => {
    CrmAiEvolutionAPI.show
      .mockRejectedValueOnce(new Error('boom'))
      .mockResolvedValueOnce(answer());
    const wrapper = mountPage();
    await flushPromises();

    expect(wrapper.find('[role="alert"]').text()).toBe(
      'Não foi possível carregar a evolução da IA.'
    );
    await wrapper
      .find('[data-testid="crm-ai-evolution-retry"]')
      .trigger('click');
    await flushPromises();

    expect(CrmAiEvolutionAPI.show).toHaveBeenCalledTimes(2);
    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
  });
});
