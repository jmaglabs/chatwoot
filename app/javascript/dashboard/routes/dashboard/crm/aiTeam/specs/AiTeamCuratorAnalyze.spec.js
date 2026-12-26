import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import CrmKnowledgeLearningAPI from 'dashboard/api/crmKnowledgeLearning';
import CrmConversationAnalysesAPI from 'dashboard/api/crmConversationAnalyses';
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
vi.mock('dashboard/api/crmConversationAnalyses', () => ({
  default: {
    estimate: vi.fn(),
    analyzeMany: vi.fn(),
    progress: vi.fn(),
    cancel: vi.fn(),
  },
}));

const estimate = (extra = {}) => ({
  count: 12,
  available: 12,
  no_customer: 0,
  per_conversation_cents: 0.25,
  total_cents: 3,
  cap_cents: 3.9,
  remaining_cents: 900,
  confirm_cents: 100,
  needs_confirmation: false,
  over_budget: false,
  enabled: true,
  audit_enabled: true,
  running: false,
  blocked_reason: null,
  last_run: null,
  ...extra,
});

const MINI = { provider: 'openai', model: 'gpt-4.1-mini', total_cents: 200 };
const FULL = { provider: 'openai', model: 'gpt-4.1', total_cents: 900 };
const pendingEstimate = (extra = {}) => ({
  count: 40,
  queued: 40,
  limit: 3000,
  options: [FULL, { ...MINI, default: true }],
  remaining_cents: 900,
  blocked_reason: null,
  running: false,
  ...extra,
});

// Aprender and Avaliar on, as in most accounts.
const mountAnalyze = async (props = {}) => {
  const wrapper = mount(AiTeamCuratorAnalyze, {
    props: { enabled: true, evaluates: true, ...props },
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
  inbox_ids: undefined,
  only: undefined,
  // No limit: all the conversations of the period.
  max: '',
};
const PENDING_FIELDS = {
  period: '30',
  from: undefined,
  to: undefined,
  max: '',
  inboxIds: [],
  statuses: ['open', 'pending', 'snoozed'],
  again: false,
};

describe('AiTeamCuratorAnalyze', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({ data: estimate() });
    CrmConversationAnalysesAPI.estimate.mockResolvedValue({
      data: pendingEstimate(),
    });
    CrmConversationAnalysesAPI.progress.mockResolvedValue({
      data: { run: null },
    });
  });
  afterEach(() => vi.useRealTimers());

  it('shows how many conversations it would read and the estimated cost', async () => {
    const wrapper = await mountAnalyze();
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenCalledWith(FIELDS);
    const box = wrapper.get('[data-testid="ai-team-curator-estimate"]');
    expect(box.text()).toContain('12 conversas');
    expect(plain(box)).toContain('US$ 0,03');
    expect(box.text()).toContain('Aprender e avaliar');
    // One reading: no sum to show, and the other one was not even asked for.
    expect(wrapper.find('[data-testid="ai-team-curator-total"]').exists()).toBe(
      false
    );
    expect(CrmConversationAnalysesAPI.estimate).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('Só sugere');
    expect(
      wrapper.findAllComponents(RouterLinkStub).map(link => link.props('to'))
    ).toMatchObject([
      { name: 'crm_attendance', query: { tab: 'pending' } },
      { name: 'crm_ai_knowledge' },
    ]);
  });

  it.each([
    ['do-evaluate', 'learn', 'Aprender'],
    ['do-learn', 'evaluate', 'Avaliar'],
  ])('reads for one part only, without %s', async (off, only, label) => {
    const wrapper = await mountAnalyze();
    await field(wrapper, off).setValue(false);
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenLastCalledWith({
      ...FIELDS,
      only,
    });
    expect(field(wrapper, 'line-reading').text()).toContain(label);
  });

  it('says how many get no score because the customer never wrote', async () => {
    const wrapper = await mountAnalyze();
    expect(
      wrapper.find('[data-testid="ai-team-curator-no-customer"]').exists()
    ).toBe(false);

    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({ no_customer: 1200 }),
    });
    const other = await mountAnalyze();
    expect(field(other, 'no-customer').text()).toBe(
      '1.200 sem fala do cliente: servem para aprender, mas não recebem nota.'
    );
    await field(other, 'do-learn').setValue(false);
    await flushPromises();
    expect(field(other, 'no-customer').text()).toBe(
      '1.200 ficam de fora, sem custo: o cliente não escreveu.'
    );
  });

  it('asks for something to do when nothing is checked', async () => {
    const wrapper = await mountAnalyze();
    await field(wrapper, 'do-learn').setValue(false);
    await field(wrapper, 'do-evaluate').setValue(false);
    expect(field(wrapper, 'fields').text()).toContain('Marque ao menos uma');
    expect(wrapper.find('[data-testid="ai-team-curator-start"]').exists()).toBe(
      false
    );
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
      'Todo o período',
      'Período personalizado',
    ]);

    vi.useFakeTimers();
    await field(wrapper, 'period').setValue('all');
    await field(wrapper, 'inbox').setValue(true);
    expect(field(wrapper, 'fields').text()).toBe('Marque ao menos uma caixa.');
    expect(field(wrapper, 'inboxes').text()).toContain('[TESTE] Suporte');

    const boxes = field(wrapper, 'inboxes').findAll('input');
    await boxes[0].setValue(true);
    await boxes[1].setValue(true);
    await vi.advanceTimersByTimeAsync(600);
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenLastCalledWith({
      ...FIELDS,
      period: 'all',
      inbox_ids: [3, 4],
    });
    expect(startButton(wrapper).attributes('disabled')).toBeUndefined();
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
    const wrapper = await mountAnalyze({ limit: 5 });
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenLastCalledWith({
      ...FIELDS,
      max: 5,
    });
    expect(wrapper.find('input[type="number"]').exists()).toBe(false);
    expect(field(wrapper, 'line-reading').text()).toContain('5 conversas');
    expect(field(wrapper, 'line-reading').text()).toContain(
      'Vai ler as 5 mais recentes, pelo limite da aba Geral.'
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
    expect(plain(confirm)).toContain('Analisar por cerca de US$ 0,03?');
    expect(plain(confirm)).toContain(
      'Aprender e avaliar: 12 conversas. Para sozinha se o custo chegar a US$ 0,039 (30% acima).'
    );

    await field(wrapper, 'confirm-start').trigger('click');
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.start).toHaveBeenCalledWith({
      ...FIELDS,
      confirmed: true,
      confirmed_cents: 3,
    });
    expect(alert).toHaveBeenCalledWith('A análise de 12 conversas começou.');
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
      'Analisar por cerca de US$ 5,00?'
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
    expect(startButton(wrapper).attributes('disabled')).toBeDefined();
    wrapper.unmount();
  });

  it('cannot start with nothing new', async () => {
    CrmKnowledgeLearningAPI.estimate.mockResolvedValue({
      data: estimate({ count: 0, available: 0 }),
    });
    const wrapper = await mountAnalyze();
    expect(startButton(wrapper).attributes('disabled')).toBeDefined();
    expect(field(wrapper, 'line-reading').text()).toContain(
      'Nenhuma conversa com resposta da equipe mudou'
    );

    await field(wrapper, 'do-learn').setValue(false);
    await flushPromises();
    expect(field(wrapper, 'line-reading').text()).toContain(
      'Nenhuma conversa para avaliar'
    );
  });

  it('with Aprender and Avaliar off, still looks for what is pending', async () => {
    const wrapper = await mountAnalyze({ enabled: false, evaluates: false });
    ['do-learn', 'do-evaluate'].forEach(name => {
      expect(field(wrapper, name).element.checked).toBe(false);
      expect(field(wrapper, name).attributes('disabled')).toBeDefined();
    });
    expect(wrapper.text()).toContain('Aprender está desligado');
    expect(field(wrapper, 'do-pending').element.checked).toBe(true);
    expect(CrmConversationAnalysesAPI.estimate).toHaveBeenCalledWith(
      PENDING_FIELDS
    );
    expect(startButton(wrapper).attributes('disabled')).toBeUndefined();
  });

  it('counts again when a part is turned on and saved', async () => {
    const wrapper = await mountAnalyze({ enabled: false });
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenLastCalledWith({
      ...FIELDS,
      only: 'evaluate',
    });
    await wrapper.setProps({ enabled: true });
    await flushPromises();
    expect(CrmKnowledgeLearningAPI.estimate).toHaveBeenLastCalledWith(FIELDS);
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
    expect(field(wrapper, 'running').text()).toContain('Aprender e avaliar');
    expect(field(wrapper, 'running').text()).toContain(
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

  describe('looking for what is pending', () => {
    const withPending = async props => {
      const wrapper = await mountAnalyze(props);
      await field(wrapper, 'do-pending').setValue(true);
      await flushPromises();
      return wrapper;
    };
    const confirmStart = async wrapper => {
      await startButton(wrapper).trigger('click');
      await field(wrapper, 'confirm-start').trigger('click');
      await flushPromises();
    };
    const run = { id: 9, status: 'running', processed: 0, total: 40 };

    it('adds the cost of the two readings, and says they are two', async () => {
      const wrapper = await withPending();
      expect(CrmConversationAnalysesAPI.estimate).toHaveBeenLastCalledWith(
        PENDING_FIELDS
      );
      expect(plain(field(wrapper, 'line-pending'))).toContain(
        '40 conversas, cerca de US$ 2,00'
      );
      expect(plain(field(wrapper, 'total'))).toContain('US$ 2,03');
      expect(field(wrapper, 'estimate').text()).toContain(
        'São duas leituras separadas'
      );

      // Another AI, another cost.
      await field(wrapper, 'model').setValue('openai|gpt-4.1');
      expect(plain(field(wrapper, 'total'))).toContain('US$ 9,03');
      await startButton(wrapper).trigger('click');
      // 903 of 900 cents left.
      expect(plain(field(wrapper, 'confirm'))).toContain('Restam US$ 9,00');
    });

    it('starts both after one yes', async () => {
      CrmKnowledgeLearningAPI.start.mockResolvedValue({
        data: estimate({ queued: 12, run_id: 5 }),
      });
      CrmConversationAnalysesAPI.analyzeMany.mockResolvedValue({
        data: { queued: 40, run },
      });
      const wrapper = await withPending();
      await startButton(wrapper).trigger('click');
      expect(CrmKnowledgeLearningAPI.start).not.toHaveBeenCalled();
      expect(CrmConversationAnalysesAPI.analyzeMany).not.toHaveBeenCalled();

      await field(wrapper, 'confirm-start').trigger('click');
      await flushPromises();
      expect(CrmKnowledgeLearningAPI.start).toHaveBeenCalledTimes(1);
      expect(CrmConversationAnalysesAPI.analyzeMany).toHaveBeenCalledWith(
        PENDING_FIELDS,
        { provider: 'openai', model: 'gpt-4.1-mini' }
      );
      expect(alert).toHaveBeenCalledWith(
        'As duas análises começaram. Acompanhe aqui.'
      );
      expect(
        wrapper.get('[data-testid="pending-analysis-text"]').text()
      ).toContain('0 de 40');
      wrapper.unmount();
    });

    it('starts nothing when the first one is refused', async () => {
      CrmKnowledgeLearningAPI.start.mockRejectedValue({
        response: {
          status: 422,
          data: estimate({ error: 'confirmation_required', total_cents: 9 }),
        },
      });
      const wrapper = await withPending();
      await confirmStart(wrapper);
      expect(CrmConversationAnalysesAPI.analyzeMany).not.toHaveBeenCalled();
      expect(plain(field(wrapper, 'confirm'))).toContain('US$ 2,09');
    });

    it('says when only the first one started', async () => {
      CrmKnowledgeLearningAPI.start.mockResolvedValue({
        data: estimate({ queued: 12 }),
      });
      CrmConversationAnalysesAPI.analyzeMany.mockRejectedValue({
        response: { data: { error: 'running' } },
      });
      await confirmStart(await withPending());
      expect(alert).toHaveBeenCalledTimes(1);
      expect(alert.mock.calls[0][0]).toContain(
        'Aprender e avaliar começou, mas a busca de pendências não'
      );
    });

    it('one that runs does not hold the other', async () => {
      CrmConversationAnalysesAPI.estimate.mockResolvedValue({
        data: pendingEstimate({ running: true }),
      });
      CrmKnowledgeLearningAPI.start.mockResolvedValue({
        data: estimate({ queued: 12 }),
      });
      const wrapper = await withPending();
      expect(field(wrapper, 'line-pending').text()).toContain(
        'Já há uma análise em andamento'
      );
      await confirmStart(wrapper);
      expect(CrmKnowledgeLearningAPI.start).toHaveBeenCalledTimes(1);
      expect(CrmConversationAnalysesAPI.analyzeMany).not.toHaveBeenCalled();
      expect(alert).toHaveBeenCalledWith('A análise de 12 conversas começou.');
    });

    it('closes the question when the other reading ends meanwhile', async () => {
      vi.useFakeTimers();
      CrmKnowledgeLearningAPI.estimate
        .mockResolvedValueOnce({ data: estimate({ running: true }) })
        .mockResolvedValueOnce({ data: estimate({ running: true }) })
        .mockResolvedValue({ data: estimate() });
      const wrapper = await withPending();
      await startButton(wrapper).trigger('click');
      expect(plain(field(wrapper, 'confirm'))).toContain('US$ 2,00');

      // Still running: the question stays.
      await vi.advanceTimersByTimeAsync(10000);
      await flushPromises();
      expect(field(wrapper, 'confirm').exists()).toBe(true);

      await vi.advanceTimersByTimeAsync(10000);
      await flushPromises();
      expect(
        wrapper.find('[data-testid="ai-team-curator-confirm"]').exists()
      ).toBe(false);
      expect(plain(field(wrapper, 'total'))).toContain('US$ 2,03');
      expect(CrmConversationAnalysesAPI.analyzeMany).not.toHaveBeenCalled();
      wrapper.unmount();
    });

    it('follows the limit of Geral, the statuses and "again"', async () => {
      vi.useFakeTimers();
      CrmConversationAnalysesAPI.estimate.mockResolvedValue({
        data: pendingEstimate({ queued: 5 }),
      });
      const wrapper = await withPending({ limit: 5 });
      expect(field(wrapper, 'line-pending').text()).toContain(
        'Vai ler as 5 mais recentes, pelo limite da aba Geral.'
      );
      await field(wrapper, 'status-snoozed').setValue(false);
      await field(wrapper, 'again').setValue(true);
      await vi.advanceTimersByTimeAsync(600);
      expect(CrmConversationAnalysesAPI.estimate).toHaveBeenLastCalledWith({
        ...PENDING_FIELDS,
        max: 5,
        statuses: ['open', 'pending'],
        again: true,
      });
      await field(wrapper, 'status-open').setValue(false);
      await field(wrapper, 'status-pending').setValue(false);
      expect(field(wrapper, 'fields').text()).toContain('status de conversa');
    });

    it('says how many fit at a time without a limit', async () => {
      CrmConversationAnalysesAPI.estimate.mockResolvedValue({
        data: pendingEstimate({ count: 4200, queued: 3000 }),
      });
      expect(field(await withPending(), 'line-pending').text()).toContain(
        'Vai ler as 3.000 mais recentes, o máximo por vez.'
      );
    });

    it('shows the run already going, with a way to cancel', async () => {
      CrmConversationAnalysesAPI.progress.mockResolvedValue({ data: { run } });
      CrmConversationAnalysesAPI.cancel.mockResolvedValue({
        data: { run: { ...run, status: 'ok', cancelled: true } },
      });
      const wrapper = await mountAnalyze();
      await wrapper
        .get('[data-testid="pending-analysis-cancel"]')
        .trigger('click');
      await flushPromises();
      expect(CrmConversationAnalysesAPI.cancel).toHaveBeenCalled();
      expect(wrapper.text()).toContain('Análise cancelada');
    });
  });
});
