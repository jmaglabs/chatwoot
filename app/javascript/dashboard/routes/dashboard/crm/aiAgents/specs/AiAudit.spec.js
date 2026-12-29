import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { reactive, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import AiAuditReport from '../components/AiAuditReport.vue';
import AiAuditSettings from '../components/AiAuditSettings.vue';
import AiAuditCriteria from '../components/AiAuditCriteria.vue';
import AiAuditEvolution from '../components/AiAuditEvolution.vue';
import AiAuditMySummary from '../components/AiAuditMySummary.vue';
import { scoreTone, settingParams, validRunAt } from '../audit';
import { activityQuery, activityTab, runView } from '../helpers';

// Real messages: also proves every text of the audit exists.
const i18n = withFullI18n();
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ alert: vi.fn(), getters: {} }));
const route = reactive({ name: 'crm_ai_audit', query: {} });
const router = {
  push: vi.fn(to => Object.assign(route, { query: to.query })),
  replace: vi.fn(to => Object.assign(route, { query: to.query })),
};

vi.mock('vue-router', async original => ({
  ...(await original()),
  useRoute: () => route,
  useRouter: () => router,
}));
vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: name => ref(mocks.getters[name]),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAiAudit', () => ({
  default: {
    show: vi.fn(),
    update: vi.fn(),
    report: vi.fn(),
    evolution: vi.fn(),
    mySummary: vi.fn(),
    createCriterion: vi.fn(),
    updateCriterion: vi.fn(),
    deleteCriterion: vi.fn(),
  },
}));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="tabs" /></header>',
  },
}));
vi.mock('../components/AiSetupWarning.vue', () => ({
  default: { template: '<div />' },
}));
vi.mock(
  '../../../settings/reports/components/sections/ReportDailyChart.vue',
  () => ({
    default: {
      props: ['title', 'series', 'daily', 'formatValue'],
      template: '<div data-testid="chart-stub">{{ daily.length }}</div>',
    },
  })
);

// Fictional data, as the API sends it.
const criterion = attributes => ({
  id: 1,
  name: 'Resolveu a dúvida',
  description: 'Sem o cliente perguntar de novo.',
  weight: 3,
  scale: 'score',
  position: 1,
  active: true,
  ...attributes,
});
const setup = attributes => ({
  setting: {
    enabled: false,
    inbox_ids: [],
    audience: 'both',
    run_at: '23:00',
    conversation_statuses: ['resolved', 'snoozed'],
    include_calls: true,
    share_with_agents: false,
    last_run_on: null,
  },
  criteria: [criterion()],
  estimate: {
    basis: 'price',
    model: 'test-model',
    per_review_cents: 0.2,
    reviews_per_day: 30,
    daily_cents: 6,
    monthly_cents: 180,
    max_daily_cents: 10,
  },
  timezone: 'America/Sao_Paulo',
  blocked_reason: null,
  last_run: null,
  ...attributes,
});
const report = attributes => ({
  date: '2026-12-19',
  overall: 7.4,
  totals: {
    conversations: 12,
    calls: 3,
    calls_rated: 2,
    no_transcript: 1,
    missed_calls: 1,
    callbacks: 0,
    errors: 0,
  },
  criteria: [{ id: 1, name: 'Resolveu a dúvida', scale: 'score', score: 6.5 }],
  agents: [
    {
      type: 'user',
      id: 7,
      name: 'Atendente Teste',
      score: 5.5,
      reviews: 4,
      calls: 1,
      missed_without_callback: 1,
      weakest: { id: 1, name: 'Resolveu a dúvida', score: 4 },
      tips: [
        {
          review_id: 10,
          score: 4,
          channel: 'conversation',
          conversation_id: 55,
          text: 'Confirme o prazo antes de encerrar.',
          excerpt: 'vou ver e te aviso',
        },
      ],
    },
  ],
  low: [
    {
      review_id: 10,
      score: 4,
      channel: 'conversation',
      conversation_id: 55,
      summary: 'Cliente ficou sem o prazo.',
      handled_by: 'human',
      agent_name: 'Atendente Teste',
    },
    {
      review_id: 11,
      score: 3,
      channel: 'call',
      conversation_id: null,
      summary: 'Ligação sem retorno.',
      handled_by: 'ai',
      agent_name: null,
    },
  ],
  days: ['2026-12-19', '2026-12-18'],
  ...attributes,
});

const stubs = { RouterLink: true, Icon: true };
const mountIt = async (component, props = {}) => {
  const wrapper = mount(component, { props, global: { stubs } });
  await flushPromises();
  return wrapper;
};
const has = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`).exists();
const all = (wrapper, id) => wrapper.findAll(`[data-testid="${id}"]`);

beforeEach(() => {
  route.name = 'crm_ai_audit';
  route.query = {};
  router.push.mockClear();
  router.replace.mockClear();
  mocks.alert.mockReset();
  mocks.getters = {
    getCurrentRole: 'administrator',
    'inboxes/getInboxes': [
      { id: 3, name: 'WhatsApp Teste' },
      { id: 4, name: 'Site Teste' },
    ],
  };
  Object.values(CrmAiAuditAPI).forEach(fn => fn.mockReset());
  CrmAiAuditAPI.show.mockResolvedValue({ data: setup() });
  CrmAiAuditAPI.report.mockResolvedValue({ data: report() });
  CrmAiAuditAPI.evolution.mockResolvedValue({ data: { days: [] } });
  CrmAiAuditAPI.mySummary.mockResolvedValue({ data: { shared: false } });
});

describe('audit helpers', () => {
  it('reads the page tab and maps the old audit tabs', () => {
    expect(activityTab({})).toBe('resumo');
    expect(activityTab({ aba: 'conversas' })).toBe('conversas');
    expect(activityTab({ aba: 'relatorio' })).toBe('resumo');
    expect(activityQuery({ aba: 'criterios', dia: 'x' })).toEqual({
      aba: 'resumo',
      configurar: '1',
      dia: 'x',
    });
    expect(activityQuery({ aba: 'segundo-plano' })).toEqual({
      aba: 'execucoes',
      ver: 'segundo-plano',
    });
    expect(activityQuery({ aba: 'nada' })).toEqual({ aba: 'resumo' });
    expect(runView({ ver: 'segundo-plano' })).toBe('segundo-plano');
    expect(runView({ ver: 'x' })).toBe('mensagens');
  });

  it('reads the score tone and the form values', () => {
    expect([null, 3, 6.5, 9].map(scoreTone)).toEqual([
      'none',
      'low',
      'mid',
      'good',
    ]);
    expect(validRunAt('23:00')).toBe(true);
    expect(validRunAt('24:00')).toBe(false);
    expect(
      settingParams({
        enabled: 1,
        audience: 'x',
        run_at: '08:30',
        include_calls: 0,
        share_with_agents: true,
        inbox_ids: ['4', 3],
        conversation_statuses: ['open', 'x', 'resolved'],
      })
    ).toEqual({
      enabled: true,
      audience: 'both',
      run_at: '08:30',
      include_calls: false,
      share_with_agents: true,
      inbox_ids: [3, 4],
      conversation_statuses: ['resolved', 'open'],
    });
  });
});

// The page with the tabs is in AiActivityPage.spec.js (Uso e auditoria da IA).

describe('daily report', () => {
  it('shows the scores, the calls, the attendants and the low scores', async () => {
    const wrapper = await mountIt(AiAuditReport);

    expect(CrmAiAuditAPI.report).toHaveBeenCalledWith('');
    expect(wrapper.get('[data-testid="audit-overall"]').text()).toContain(
      '7.4'
    );
    expect(wrapper.get('[data-testid="audit-stat-calls"]').text()).toContain(
      '2 rated, 1 with no transcript or recording'
    );
    expect(has(wrapper, 'audit-stat-errors')).toBe(false);
    expect(has(wrapper, 'audit-stat-no-customer')).toBe(false);
    expect(all(wrapper, 'audit-criterion-row')).toHaveLength(1);
    expect(wrapper.get('[data-testid="audit-agents"]').text()).toContain(
      'Confirme o prazo antes de encerrar.'
    );
    const low = all(wrapper, 'audit-low');
    expect(low).toHaveLength(2);
    expect(low[1].text()).toContain('AI');
    // A call has its own rating to open, with or without a conversation.
    expect(all(wrapper, 'audit-low-link')).toHaveLength(2);
  });

  it('counts the ones without a score apart from the failures', async () => {
    const totals = { conversations: 0, calls: 0, errors: 0 };
    CrmAiAuditAPI.report.mockResolvedValue({
      data: report({
        totals: { ...totals, no_customer: 9, not_applicable: 2 },
        agents: [],
      }),
    });
    const wrapper = await mountIt(AiAuditReport);

    expect(has(wrapper, 'audit-report-empty')).toBe(false);
    expect(has(wrapper, 'audit-stat-errors')).toBe(false);
    const noCustomer = wrapper.get('[data-testid="audit-stat-no-customer"]');
    expect(noCustomer.text()).toContain('No customer message');
    expect(noCustomer.text()).toContain('9');
    expect(
      wrapper.get('[data-testid="audit-stat-not-applicable"]').text()
    ).toContain('no criterion fits');
  });

  it('loads the day of the address and changes it', async () => {
    route.query = { dia: '2026-12-18' };
    const wrapper = await mountIt(AiAuditReport);

    expect(CrmAiAuditAPI.report).toHaveBeenCalledWith('2026-12-18');
    await wrapper.get('[data-testid="audit-day"]').setValue('2026-12-19');
    expect(router.replace).toHaveBeenLastCalledWith({
      query: { dia: '2026-12-19' },
    });
  });

  it('explains what to do when nothing was rated yet', async () => {
    CrmAiAuditAPI.report.mockResolvedValue({
      data: report({
        overall: null,
        totals: { conversations: 0, calls: 0, errors: 0 },
        criteria: [],
        agents: [],
        low: [],
        days: [],
      }),
    });
    const wrapper = await mountIt(AiAuditReport);

    expect(has(wrapper, 'audit-report-empty')).toBe(true);
    expect(has(wrapper, 'audit-overall')).toBe(false);
  });

  it('offers to try again when the report fails', async () => {
    CrmAiAuditAPI.report.mockRejectedValueOnce(new Error('boom'));
    const wrapper = await mountIt(AiAuditReport);

    expect(wrapper.get('[role="alert"]').text()).toBe(
      'Could not load the audit.'
    );
    await wrapper.findAll('button').at(-1).trigger('click');
    await flushPromises();
    expect(has(wrapper, 'audit-overall')).toBe(true);
  });
});

describe('audit settings', () => {
  it('says the estimate in singular for one service and plural for more', async () => {
    const textFor = async n => {
      const data = setup();
      data.estimate = { ...data.estimate, reviews_per_day: n };
      const wrapper = await mountIt(AiAuditSettings, { data });
      return wrapper.get('[data-testid="audit-estimate"]').text();
    };
    expect(await textFor(1)).toContain('about 1 service a day');
    expect(await textFor(2)).toContain('about 2 services a day');
    i18n.global.locale.value = 'pt_BR';
    try {
      expect(await textFor(1)).toContain('cerca de 1 atendimento por dia');
      expect(await textFor(2)).toContain('cerca de 2 atendimentos por dia');
      expect(await textFor(0)).toContain('cerca de 0 atendimentos por dia');
    } finally {
      i18n.global.locale.value = 'en';
    }
  });

  it('shows the estimate and saves what was chosen', async () => {
    const saved = setup({ setting: { ...setup().setting, enabled: true } });
    CrmAiAuditAPI.update.mockResolvedValue({ data: saved });
    const wrapper = await mountIt(AiAuditSettings, { data: setup() });

    expect(wrapper.get('[data-testid="audit-estimate"]').text()).toContain(
      'about 30 services a day'
    );
    expect(wrapper.get('[data-testid="audit-last-run"]').text()).toContain(
      'Has not run yet.'
    );
    await wrapper.get('[data-testid="audit-enabled"]').trigger('click');
    await wrapper.get('[data-testid="audit-run-at"]').setValue('22:30');
    await wrapper.get('[data-testid="audit-audience-humans"]').setValue(true);
    await wrapper.get('[data-testid="audit-settings-save"]').trigger('click');
    await flushPromises();

    expect(CrmAiAuditAPI.update).toHaveBeenCalledWith({
      enabled: true,
      audience: 'humans',
      run_at: '22:30',
      include_calls: true,
      share_with_agents: false,
      inbox_ids: [],
      conversation_statuses: ['resolved', 'snoozed'],
    });
    expect(wrapper.emitted('saved')[0]).toEqual([saved]);
    expect(mocks.alert).toHaveBeenCalledWith('Audit saved.');
  });

  it('has no limit of its own, and leaves the cost to the card of the Curador', async () => {
    const wrapper = await mountIt(AiAuditSettings, { data: setup() });
    expect(wrapper.find('input[type="number"]').exists()).toBe(false);

    await wrapper.setProps({ showEstimate: false });
    expect(has(wrapper, 'audit-estimate')).toBe(false);
  });

  it('chooses which conversations to rate, by status, at least one', async () => {
    const wrapper = await mountIt(AiAuditSettings, {
      data: setup(),
      embedded: true,
    });
    const form = () => wrapper.vm.params().conversation_statuses;
    const toggle = status =>
      wrapper
        .get(`[data-testid="audit-status-${status}"] input`)
        .setValue(!form().includes(status));
    expect(wrapper.vm.isDirty).toBe(false);

    await toggle('open');
    expect(wrapper.vm.isDirty).toBe(true);
    expect(form()).toEqual(['resolved', 'snoozed', 'open']);

    await toggle('open');
    expect(wrapper.vm.isDirty).toBe(false);
    await toggle('resolved');
    await toggle('snoozed');
    expect(has(wrapper, 'audit-status-invalid')).toBe(true);
    expect(wrapper.vm.isValid).toBe(false);
  });

  it('does not turn on without an active criterion or with a bad time', async () => {
    const wrapper = await mountIt(AiAuditSettings, {
      data: setup({ criteria: [criterion({ active: false })] }),
    });
    const save = () => wrapper.get('[data-testid="audit-settings-save"]');

    await wrapper.get('[data-testid="audit-enabled"]').trigger('click');
    expect(has(wrapper, 'audit-needs-criteria')).toBe(true);
    expect(save().attributes('disabled')).toBeDefined();

    await wrapper.get('[data-testid="audit-enabled"]').trigger('click');
    await wrapper.get('[data-testid="audit-run-at"]').setValue('');
    expect(save().attributes('disabled')).toBeDefined();
  });

  it.each([
    [{ status: 'ok', stopped: 'payment_required' }, 'has no credit'],
    [
      { status: 'error', stopped: 'error', error_code: 'unauthorized' },
      'Add a valid key in Settings > Integrations.',
    ],
  ])('says why the last round stopped or failed', async (run, text) => {
    const wrapper = await mountIt(AiAuditSettings, {
      data: setup({
        last_run: {
          started_at: '2026-12-19T23:00:00Z',
          items_processed: 3,
          skip_reason: null,
          error_code: null,
          ...run,
        },
      }),
    });

    expect(wrapper.get('[data-testid="audit-last-run"]').text()).toContain(
      text
    );
  });

  it('says why the last round rated nothing', async () => {
    const wrapper = await mountIt(AiAuditSettings, {
      data: setup({
        last_run: {
          status: 'skipped',
          started_at: '2026-12-19T23:00:00Z',
          items_processed: 0,
          skip_reason: 'no_criteria',
          error_code: null,
        },
      }),
    });

    expect(wrapper.get('[data-testid="audit-last-run"]').text()).toContain(
      'The audit has no active criteria yet.'
    );
  });
});

describe('audit criteria', () => {
  it('adds the five examples in order when there is none', async () => {
    CrmAiAuditAPI.createCriterion.mockResolvedValue({ data: {} });
    const wrapper = await mountIt(AiAuditCriteria, { criteria: [] });

    expect(has(wrapper, 'audit-criteria-empty')).toBe(true);
    await wrapper
      .get('[data-testid="audit-criteria-examples"]')
      .trigger('click');
    await flushPromises();

    const names = CrmAiAuditAPI.createCriterion.mock.calls.map(
      ([params]) => params.name
    );
    expect(names).toEqual([
      'Greeted the customer',
      'Solved the question',
      'Polite and clear',
      'Agreed on the next step',
      'Right information',
    ]);
    expect(wrapper.emitted('changed')).toHaveLength(1);
    expect(mocks.alert).toHaveBeenCalledWith(
      'Examples added. Adjust them your way.'
    );
  });

  it('asks again before deleting a criterion', async () => {
    CrmAiAuditAPI.deleteCriterion.mockResolvedValue({});
    const wrapper = await mountIt(AiAuditCriteria, {
      criteria: [criterion()],
    });

    await wrapper
      .get('[data-testid="audit-criterion-delete"]')
      .trigger('click');
    expect(CrmAiAuditAPI.deleteCriterion).not.toHaveBeenCalled();
    await wrapper
      .get('[data-testid="audit-criterion-delete-confirm"]')
      .trigger('click');
    await flushPromises();

    expect(CrmAiAuditAPI.deleteCriterion).toHaveBeenCalledWith(1);
    expect(wrapper.emitted('changed')).toHaveLength(1);
  });

  it('stops adding at fifteen criteria', async () => {
    const criteria = Array.from({ length: 15 }, (_, index) =>
      criterion({ id: index + 1 })
    );
    const wrapper = await mountIt(AiAuditCriteria, { criteria });

    expect(has(wrapper, 'audit-criterion-add')).toBe(false);
    expect(has(wrapper, 'audit-criteria-full')).toBe(true);
  });
});

describe('audit evolution', () => {
  it('loads 30 days, then the chosen period, most recent day first', async () => {
    CrmAiAuditAPI.evolution.mockResolvedValue({
      data: {
        days: [
          { date: '2026-12-18', overall: 6, human: 5.5, ai: 7, reviews: 9 },
          { date: '2026-12-19', overall: 7.5, human: 7, ai: 8, reviews: 11 },
        ],
      },
    });
    const wrapper = await mountIt(AiAuditEvolution);

    expect(CrmAiAuditAPI.evolution).toHaveBeenCalledWith(30);
    const rows = all(wrapper, 'audit-evolution-row');
    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('7.5');
    await wrapper.get('[data-testid="audit-period-7"]').trigger('click');
    await flushPromises();
    expect(CrmAiAuditAPI.evolution).toHaveBeenLastCalledWith(7);
  });

  it('says when the period has no scores', async () => {
    const wrapper = await mountIt(AiAuditEvolution);

    expect(has(wrapper, 'audit-evolution-empty')).toBe(true);
  });
});

describe('my audit summary', () => {
  it('shows the own card when the administrator shared it', async () => {
    const { low, ...mine } = report();
    CrmAiAuditAPI.mySummary.mockResolvedValue({
      data: { ...mine, shared: true },
    });
    const wrapper = await mountIt(AiAuditMySummary);

    expect(low).toHaveLength(2);
    expect(CrmAiAuditAPI.mySummary).toHaveBeenCalledWith({ date: '' });
    expect(has(wrapper, 'audit-my-not-shared')).toBe(false);
    expect(wrapper.text()).toContain('Atendente Teste');
    expect(wrapper.text()).toContain('Confirme o prazo antes de encerrar.');
  });

  it('says nothing was rated for the attendant on that day', async () => {
    CrmAiAuditAPI.mySummary.mockResolvedValue({
      data: { ...report(), agents: [], shared: true },
    });
    const wrapper = await mountIt(AiAuditMySummary);

    expect(has(wrapper, 'audit-my-empty')).toBe(true);
  });
});
