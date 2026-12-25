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
  basis: 'history',
  per_conversation_cents: 0.25,
  total_cents: 3,
  cap_cents: 3.9,
  remaining_cents: 900,
  confirm_cents: 100,
  needs_confirmation: false,
  over_budget: false,
  enabled: true,
  running: false,
  blocked_reason: null,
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
const field = (wrapper, name) =>
  wrapper.get(`[data-testid="ai-team-curator-${name}"]`);
const FIELDS = {
  period: '30',
  from: undefined,
  to: undefined,
  inbox_id: undefined,
  // No limit: all the conversations of the period.
  max: '',
};

describe('AiTeamCuratorAnalyze', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({ data: estimate() });
  });
  afterEach(() => vi.useRealTimers());

  it('shows how many conversations it would read and the estimated cost', async () => {
    const wrapper = await mountAnalyze();
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenCalledWith(FIELDS);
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

  it('has the last 30 days chosen, and counts again for another period and inbox', async () => {
    const wrapper = await mountAnalyze();
    expect(field(wrapper, 'period').element.value).toBe('30');
    expect(
      field(wrapper, 'period')
        .findAll('option')
        .map(option => option.text())
    ).toEqual([
      'Últimos 7 dias',
      'Últimos 30 dias',
      'Últimos 90 dias',
      'Período personalizado',
    ]);

    await field(wrapper, 'period').setValue('90');
    await flushPromises();
    await field(wrapper, 'inbox').setValue('4');
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenLastCalledWith({
      ...FIELDS,
      period: '90',
      inbox_id: '4',
    });
    expect(wrapper.text()).toContain('[TESTE] Suporte');
  });

  it('waits for the two dates of a custom period, and refuses inverted ones', async () => {
    vi.useFakeTimers({ now: new Date(2026, 11, 25, 12) });
    const wrapper = await mountAnalyze();
    await field(wrapper, 'period').setValue('custom');
    await field(wrapper, 'from').setValue('2026-12-10');
    await vi.advanceTimersByTimeAsync(600);
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenCalledTimes(1);
    expect(field(wrapper, 'fields').text()).toContain('Escolha as duas datas');
    expect(wrapper.find('[data-testid="ai-team-curator-start"]').exists()).toBe(
      false
    );

    await field(wrapper, 'to').setValue('2026-12-01');
    await vi.advanceTimersByTimeAsync(600);
    expect(field(wrapper, 'fields').text()).toContain('Confira as datas');
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenCalledTimes(1);

    await field(wrapper, 'to').setValue('2026-12-20');
    await vi.advanceTimersByTimeAsync(600);
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenLastCalledWith({
      ...FIELDS,
      period: 'custom',
      from: '2026-12-10',
      to: '2026-12-20',
    });
    expect(startButton(wrapper).attributes('disabled')).toBeUndefined();
  });

  it('reads up to the one limit above, and says so', async () => {
    vi.useFakeTimers();
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({ count: 5, available: 12 }),
    });
    const wrapper = await mountAnalyze({ enabled: true, limit: 5 });
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenLastCalledWith({
      ...FIELDS,
      max: 5,
    });
    expect(wrapper.find('input[type="number"]').exists()).toBe(false);
    expect(field(wrapper, 'estimate').text()).toContain('12 conversas');
    expect(field(wrapper, 'will-read').text()).toBe(
      'Vai ler as 5 mais recentes, pelo limite acima.'
    );

    // Typing another limit counts again, with what is on the screen.
    await wrapper.setProps({ limit: 8 });
    expect(field(wrapper, 'counting').text()).toBe('Contando as conversas');
    await vi.advanceTimersByTimeAsync(600);
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenLastCalledWith({
      ...FIELDS,
      max: 8,
    });

    await wrapper.setProps({ limitValid: false });
    await vi.advanceTimersByTimeAsync(600);
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenCalledTimes(2);
    expect(field(wrapper, 'fields').text()).toContain('limite');
    expect(wrapper.find('[data-testid="ai-team-curator-start"]').exists()).toBe(
      false
    );
  });

  it('never starts before the person confirms the number and the cost', async () => {
    CrmKnowledgeLearningAPI.start.mockResolvedValue({
      data: estimate({ queued: 12, run_id: 5 }),
    });
    const wrapper = await mountAnalyze();
    await startButton(wrapper).trigger('click');
    expect(CrmKnowledgeLearningAPI.start).not.toHaveBeenCalled();
    const confirm = field(wrapper, 'confirm');
    expect(plain(confirm)).toContain(
      'Ler 12 conversas por cerca de US$ 0,03? A leitura para sozinha se o custo chegar a US$ 0,039 (30% acima).'
    );

    await field(wrapper, 'confirm-start').trigger('click');
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.start).toHaveBeenCalledWith({
      ...FIELDS,
      confirmed: true,
      confirmed_cents: 3,
    });
    expect(alert).toHaveBeenCalledWith('Leitura de 12 conversas começou.');
    expect(wrapper.emitted('started')[0][0]).toMatchObject({ run_id: 5 });
  });

  it('asks again with the new amount when the cost went up', async () => {
    CrmKnowledgeLearningAPI.start.mockRejectedValue({
      response: {
        status: 422,
        data: estimate({
          error: 'confirmation_required',
          count: 20,
          available: 20,
          total_cents: 500,
        }),
      },
    });
    const wrapper = await mountAnalyze();
    await startButton(wrapper).trigger('click');
    await field(wrapper, 'confirm-start').trigger('click');
    await flushPromises();
    expect(alert).toHaveBeenCalledWith(
      'O custo mudou. Confira o novo valor e confirme.'
    );
    expect(plain(field(wrapper, 'confirm'))).toContain(
      'Ler 20 conversas por cerca de US$ 5,00'
    );
  });

  it('closes the question when the fields change', async () => {
    const wrapper = await mountAnalyze();
    await startButton(wrapper).trigger('click');
    await field(wrapper, 'period').setValue('7');
    await flushPromises();
    expect(
      wrapper.find('[data-testid="ai-team-curator-confirm"]').exists()
    ).toBe(false);
  });

  it('says what is left of the monthly limit when the reading goes over it', async () => {
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({
        total_cents: 500,
        remaining_cents: 120,
        over_budget: true,
      }),
    });
    const wrapper = await mountAnalyze();
    await startButton(wrapper).trigger('click');
    expect(plain(field(wrapper, 'confirm'))).toContain('Restam US$ 1,20');
  });

  it('shows the last reading, and why it stopped before the end', async () => {
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({
        last_run: {
          id: 5,
          status: 'ok',
          read: 80,
          requested: 100,
          skipped: 2,
          stopped: 'cost_cap',
          cost_cents: 131,
          cap_cents: 130,
          finished_at: 1798200000,
        },
      }),
    });
    const last = field(await mountAnalyze(), 'last');
    expect(plain(last)).toContain(
      'Última leitura pedida: 80 de 100 conversas, US$ 1,31'
    );
    expect(plain(last)).toContain('o custo chegou ao teto de US$ 1,30');
    expect(last.text()).toContain('2 conversas não puderam ser lidas.');
  });

  it.each([
    ['unauthorized', 'recusou a key desta conta'],
    ['payment_required', 'está sem crédito'],
  ])('says what to do when the provider refuses: %s', async (stopped, text) => {
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({
        last_run: { id: 5, status: 'error', read: 0, requested: 5, stopped },
      }),
    });
    const last = field(await mountAnalyze(), 'last').text();
    expect(last).toContain(text);
    expect(last).not.toContain('Terminou com erro');
    expect(last).not.toContain('não puderam ser lidas');
  });

  it('says one conversation in the singular', async () => {
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({
        last_run: {
          id: 5,
          status: 'ok',
          read: 1,
          requested: 1,
          cost_cents: 0.06,
          finished_at: 1798200000,
        },
      }),
    });
    const last = plain(field(await mountAnalyze(), 'last'));
    expect(last).toContain('Última leitura pedida: 1 de 1 conversa, US$');
  });

  it('says when it is the daily round that runs', async () => {
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({
        running: true,
        last_run: { id: 5, status: 'ok', read: 4, requested: 4 },
      }),
    });
    const wrapper = await mountAnalyze();
    expect(field(wrapper, 'running').text()).toContain(
      'A rodada diária está lendo'
    );
    expect(field(wrapper, 'period').attributes('disabled')).toBeDefined();
    wrapper.unmount();
  });

  it('cannot start while off, or with nothing new', async () => {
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

  it('keeps reading the progress after a check that failed', async () => {
    vi.useFakeTimers();
    const lastRun = { id: 5, status: 'running', read: 4, requested: 12 };
    CrmKnowledgeLearningAPI.estimate
      .mockResolvedValueOnce({
        data: estimate({ running: true, last_run: lastRun }),
      })
      .mockRejectedValueOnce(new Error('network'))
      .mockResolvedValueOnce({
        data: estimate({ running: true, last_run: { ...lastRun, read: 9 } }),
      });
    const wrapper = await mountAnalyze();

    await vi.advanceTimersByTimeAsync(10000);
    expect(wrapper.text()).toContain('Lendo as conversas: 4 de 12');
    await vi.advanceTimersByTimeAsync(10000);
    expect(wrapper.text()).toContain('Lendo as conversas: 9 de 12');
    wrapper.unmount();
  });

  it('says why the API refused the reading', async () => {
    CrmKnowledgeLearningAPI.start.mockRejectedValue({
      response: { status: 409, data: { error: 'running' } },
    });
    const wrapper = await mountAnalyze();
    await startButton(wrapper).trigger('click');
    await field(wrapper, 'confirm-start').trigger('click');
    await flushPromises();
    expect(alert).toHaveBeenCalledWith(
      'Já há uma leitura em andamento. Espere ela terminar.'
    );
  });
});
