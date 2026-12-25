import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmKnowledgeLearningAPI from 'dashboard/api/crmKnowledgeLearning';
import AiTeamCuratorAnalyze from '../components/AiTeamCuratorAnalyze.vue';

withFullI18n('pt_BR');

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: name => ({ name, params: { accountId: 2 } }),
  }),
}));
vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  return {
    useMapGetter: () =>
      ref([
        { id: 3, name: '[TESTE] Vendas' },
        { id: 4, name: '[TESTE] Suporte' },
      ]),
  };
});
vi.mock('dashboard/api/crmKnowledgeLearning', () => ({
  default: { estimate: vi.fn(), start: vi.fn() },
}));

const estimate = (extra = {}) => ({
  count: 12,
  available: 12,
  limit: 500,
  basis: 'history',
  per_conversation_cents: 0.25,
  total_cents: 3,
  remaining_cents: 900,
  confirm_cents: 100,
  needs_confirmation: false,
  over_budget: false,
  enabled: true,
  running: false,
  blocked_reason: null,
  queue_full: false,
  last_run: null,
  ...extra,
});

const mountAnalyze = async (props = { enabled: true }) => {
  const wrapper = mount(AiTeamCuratorAnalyze, {
    props,
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};
// Intl puts a no-break space after "US$".
const plain = element => element.text().replace(/\u00a0/g, ' ');
const startButton = wrapper =>
  wrapper.get('[data-testid="ai-team-curator-start"]');

describe('AiTeamCuratorAnalyze', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({ data: estimate() });
  });
  afterEach(() => vi.useRealTimers());

  it('shows how many conversations it would read and the estimated cost', async () => {
    const wrapper = await mountAnalyze();
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenCalledWith({
      period: '7',
      inbox_id: undefined,
    });
    const box = wrapper.get('[data-testid="ai-team-curator-estimate"]');
    expect(box.text()).toContain('12 conversas');
    expect(plain(box)).toContain('US$ 0,03');
    expect(plain(box)).toContain('US$ 0,0025 por conversa');
    expect(wrapper.text()).toContain('Só sugere');
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toMatchObject({
      name: 'crm_ai_knowledge',
    });
  });

  it('says when the same reading also rates the service', async () => {
    const wrapper = await mountAnalyze();
    expect(
      wrapper.find('[data-testid="ai-team-curator-audits"]').exists()
    ).toBe(false);

    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({ audits: true }),
    });
    const rating = await mountAnalyze();
    expect(
      rating.get('[data-testid="ai-team-curator-audits"]').text()
    ).toContain('Inclui as notas do atendimento');
  });

  it('reads the estimate again for another period and inbox', async () => {
    const wrapper = await mountAnalyze();
    await wrapper.get('[data-testid="ai-team-curator-period"]').setValue('30');
    await flushPromises();
    await wrapper.get('[data-testid="ai-team-curator-inbox"]').setValue('4');
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenLastCalledWith({
      period: '30',
      inbox_id: '4',
    });
    expect(wrapper.text()).toContain('[TESTE] Suporte');
    expect(wrapper.text()).toContain('Todo o histórico');
  });

  it('starts a reading under the confirmation amount at once', async () => {
    CrmKnowledgeLearningAPI.start.mockResolvedValue({
      data: estimate({ queued: 12, run_id: 5 }),
    });
    const wrapper = await mountAnalyze();
    await startButton(wrapper).trigger('click');
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.start).toHaveBeenCalledWith({
      period: '7',
      inbox_id: undefined,
      confirmed: undefined,
    });
    expect(alert).toHaveBeenCalledWith('Leitura de 12 conversas começou.');
    expect(wrapper.emitted('started')[0][0]).toMatchObject({ run_id: 5 });
  });

  it('asks for a confirmation above the amount of the account', async () => {
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({ total_cents: 250, needs_confirmation: true }),
    });
    CrmKnowledgeLearningAPI.start.mockResolvedValue({
      data: estimate({ queued: 12, run_id: 6 }),
    });
    const wrapper = await mountAnalyze();
    await startButton(wrapper).trigger('click');
    expect(CrmKnowledgeLearningAPI.start).not.toHaveBeenCalled();
    const confirm = wrapper.get('[data-testid="ai-team-curator-confirm"]');
    expect(plain(confirm)).toContain('US$ 2,50');
    expect(plain(confirm)).toContain('US$ 1,00');

    await wrapper
      .get('[data-testid="ai-team-curator-confirm-start"]')
      .trigger('click');
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.start).toHaveBeenCalledWith({
      period: '7',
      inbox_id: undefined,
      confirmed: true,
    });
  });

  it('says what is left of the monthly limit when the reading goes over it', async () => {
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({
        total_cents: 500,
        remaining_cents: 120,
        needs_confirmation: true,
        over_budget: true,
      }),
    });
    const wrapper = await mountAnalyze();
    await startButton(wrapper).trigger('click');
    expect(
      plain(wrapper.get('[data-testid="ai-team-curator-confirm"]'))
    ).toContain('restam US$ 1,20');
  });

  it('cannot start while off, with nothing new or with the queue full', async () => {
    let wrapper = await mountAnalyze({ enabled: false });
    expect(startButton(wrapper).attributes('disabled')).toBeDefined();
    expect(
      wrapper.get('[data-testid="ai-team-curator-reason"]').text()
    ).toContain('A parte Aprender está desligada');

    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({ count: 0, available: 0 }),
    });
    wrapper = await mountAnalyze();
    expect(startButton(wrapper).attributes('disabled')).toBeDefined();
    expect(wrapper.text()).toContain('Nenhuma conversa nova');

    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({ queue_full: true }),
    });
    wrapper = await mountAnalyze();
    expect(startButton(wrapper).attributes('disabled')).toBeDefined();
    expect(wrapper.text()).toContain('sugestões demais');
  });

  it('shows the reading that runs and reads its progress again', async () => {
    vi.useFakeTimers();
    CrmKnowledgeLearningAPI.estimate
      .mockResolvedValueOnce({
        data: estimate({
          running: true,
          last_run: { id: 5, status: 'running', read: 4, requested: 12 },
        }),
      })
      .mockResolvedValueOnce({ data: estimate({ count: 0, available: 0 }) });
    const wrapper = await mountAnalyze();
    expect(wrapper.get('[data-testid="ai-team-curator-running"]').text()).toBe(
      'Lendo as conversas: 4 de 12'
    );
    expect(startButton(wrapper).attributes('disabled')).toBeDefined();

    await vi.advanceTimersByTimeAsync(10000);
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenCalledTimes(2);
    expect(
      wrapper.find('[data-testid="ai-team-curator-running"]').exists()
    ).toBe(false);
    wrapper.unmount();
  });

  it('says why the API refused the reading', async () => {
    CrmKnowledgeLearningAPI.start.mockRejectedValue({
      response: { status: 409, data: { error: 'running' } },
    });
    const wrapper = await mountAnalyze();
    await startButton(wrapper).trigger('click');
    await flushPromises();
    expect(alert).toHaveBeenCalledWith(
      'Já há uma leitura em andamento. Espere ela terminar.'
    );
  });
});
