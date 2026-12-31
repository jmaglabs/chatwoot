import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { nextTick, reactive, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import { useAlert } from 'dashboard/composables';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import AiTeamSettingsPage from '../pages/AiTeamSettingsPage.vue';

// The dialog of the Curador, Auditor e Treinador in tabs, with the real
// criteria and "Quando e como avaliar" in it.
withFullI18n('pt_BR');
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ dialog: [], analyze: 0 }));
const route = reactive({ name: 'crm_ai_team_settings', query: {} });
const router = { replace: vi.fn(), push: vi.fn() };
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => route,
  useRouter: () => router,
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref([{ id: 3, name: 'Site de teste' }]),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));
vi.mock('dashboard/api/crmAiTeam', () => ({
  AiTeamAgentsAPI: { get: vi.fn(), update: vi.fn() },
}));
vi.mock('dashboard/api/crmAiAudit', () => ({
  default: { show: vi.fn(), update: vi.fn(), createCriterion: vi.fn() },
}));
// The real one uses <dialog>.showModal(). Like it: one form, whose submit is
// the Salvar.
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description'],
    emits: ['confirm', 'close'],
    data: () => ({ isOpen: false }),
    methods: {
      open() {
        this.isOpen = true;
        mocks.dialog.push('open');
      },
      close() {
        this.isOpen = false;
        mocks.dialog.push('close');
        this.$emit('close');
      },
    },
    template: `<form v-if="isOpen" data-testid="dialog" @submit.prevent="$emit('confirm')"><h2>{{ title }}</h2><p data-testid="dialog-description">{{ description }}</p><slot /><slot name="footer" /></form>`,
  },
}));
vi.mock('../components/AiTeamCuratorAnalyze.vue', () => ({
  default: {
    props: ['enabled', 'limit', 'limitValid'],
    created() {
      mocks.analyze += 1;
    },
    template:
      '<div data-testid="curator-analyze" :data-limit="String(limit)"><input data-testid="analyze-from" /></div>',
  },
}));
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: { template: '<main><slot /></main>' },
}));
vi.mock('../components/AiTeamTabs.vue', () => ({
  default: { template: '<nav />' },
}));

const base = {
  allowed: true,
  available: true,
  acts: false,
  enabled: true,
  permission: 'administrator',
  instructions: true,
  custom_instructions: '',
  max_instructions: 2000,
};
const curator = (extra = {}) => ({
  ...base,
  kind: 'curator',
  suggests: true,
  rules: ['central_curator', 'suggests_only', 'never_sends', 'who'],
  learning: {
    schedule: 'daily',
    schedules: ['daily', 'on_demand'],
    daily_limit: 10,
    max_daily_limit: 100,
    confirm_cents: 100,
    pending: 3,
    running: false,
    last_run: null,
  },
  ...extra,
});
const auditor = (extra = {}) => ({
  ...base,
  kind: 'auditor',
  merged_into: 'curator',
  rules: [],
  ...extra,
});
const criterion = {
  id: 1,
  name: 'Critério de teste',
  description: 'Descrição de teste.',
  weight: 3,
  scale: 'score',
  position: 1,
  active: true,
};
const setup = (setting = {}, extra = {}) => ({
  setting: {
    enabled: true,
    inbox_ids: [],
    audience: 'both',
    run_at: '23:00',
    include_calls: true,
    share_with_agents: false,
    ...setting,
  },
  criteria: [criterion],
  estimate: {},
  timezone: 'America/Sao_Paulo',
  last_run: null,
  ...extra,
});

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const get = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);
const tab = (wrapper, key) => get(wrapper, `ai-team-curator-tab-${key}`);
const panel = (wrapper, key) => wrapper.get(`#ai-team-curator-panel-${key}`);
const openTab = (wrapper, key) => tab(wrapper, key).trigger('click');
const status = wrapper => get(wrapper, 'ai-team-save-status').text();
const saveButton = wrapper => get(wrapper, 'ai-team-curator-save');
const shown = wrapper =>
  wrapper
    .findAll('[role="tabpanel"]')
    .filter(item => item.element.style.display !== 'none')
    .map(item => item.attributes('id').replace('ai-team-curator-panel-', ''));
const save = async wrapper => {
  await get(wrapper, 'dialog').trigger('submit');
  await flushPromises();
};

const mountDialog = async ({
  query = { configurar: 'curator' },
  agents = [curator(), auditor()],
} = {}) => {
  route.query = query;
  AiTeamAgentsAPI.get.mockResolvedValue({
    data: { ai_ready: true, payload: agents },
  });
  const wrapper = mount(AiTeamSettingsPage, {
    attachTo: document.body,
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

describe('the tabs of the Curador, Auditor e Treinador', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.dialog = [];
    mocks.analyze = 0;
    CrmAiAuditAPI.show.mockResolvedValue({ data: setup() });
    AiTeamAgentsAPI.update.mockImplementation((kind, params) =>
      Promise.resolve({
        data:
          kind === 'auditor'
            ? auditor(params)
            : curator({
                ...('enabled' in params ? { enabled: params.enabled } : {}),
                learning: {
                  ...curator().learning,
                  daily_limit: params.learning_daily_limit ?? 10,
                },
              }),
      })
    );
    CrmAiAuditAPI.update.mockImplementation(params =>
      Promise.resolve({ data: setup(params) })
    );
  });

  it('opens in Geral, with one sentence over the tabs', async () => {
    const wrapper = await mountDialog();
    expect(
      wrapper
        .findAll('[role="tab"]')
        .map(item => [item.text(), item.attributes('aria-selected')])
    ).toEqual([
      ['Geral', 'true'],
      ['Analisar período', 'false'],
      ['Aprender', 'false'],
      ['Avaliar', 'false'],
      ['Como funciona', 'false'],
    ]);
    expect(shown(wrapper)).toEqual(['general']);
    expect(get(wrapper, 'dialog-description').text().match(/\./g)).toHaveLength(
      1
    );
    // Every tab and its panel point at each other.
    wrapper.findAll('[role="tab"]').forEach(item => {
      expect(
        wrapper
          .get(`#${item.attributes('aria-controls')}`)
          .attributes('aria-labelledby')
      ).toBe(item.attributes('id'));
    });
  });

  it('keeps every option in some tab', async () => {
    const wrapper = await mountDialog();
    const general = panel(wrapper, 'general');
    [
      'ai-team-curator-switch-enabled',
      'ai-team-curator-switch-partner_enabled',
      'ai-team-curator-schedule-daily',
      'ai-team-curator-schedule-on_demand',
      'ai-team-curator-daily-all',
      'ai-team-curator-daily-max',
      'ai-team-curator-daily-limit',
      'ai-team-curator-confirm-cents',
    ].forEach(id => expect(find(general, id).exists()).toBe(true));
    const learn = panel(wrapper, 'learn');
    expect(find(learn, 'ai-team-curator-pending').exists()).toBe(true);
    expect(learn.find('#ai-team-instructions-curator').exists()).toBe(true);
    const evaluate = panel(wrapper, 'evaluate');
    [
      'audit-criteria',
      'audit-run-at',
      'audit-audience-both',
      'audit-inbox',
      'audit-include-calls',
      'audit-share',
    ].forEach(id => expect(find(evaluate, id).exists()).toBe(true));
    expect(evaluate.find('#ai-team-instructions-auditor').exists()).toBe(true);
    // Its switch is in Geral and its Salvar is the one of the dialog.
    expect(find(evaluate, 'audit-enabled').exists()).toBe(false);
    expect(find(evaluate, 'audit-settings-save').exists()).toBe(false);
    expect(find(panel(wrapper, 'about'), 'ai-team-rules').exists()).toBe(true);
  });

  it('counts the period only when its tab opens, with the limit of Geral', async () => {
    const wrapper = await mountDialog();
    expect(mocks.analyze).toBe(0);
    await get(wrapper, 'ai-team-curator-daily-limit').setValue(25);
    await openTab(wrapper, 'analyze');
    expect(shown(wrapper)).toEqual(['analyze']);
    expect(get(wrapper, 'curator-analyze').attributes('data-limit')).toBe('25');
    // Coming back does not count again nor loses the period.
    await get(wrapper, 'analyze-from').setValue('2026-01-02');
    await openTab(wrapper, 'general');
    await openTab(wrapper, 'analyze');
    expect(mocks.analyze).toBe(1);
    expect(get(wrapper, 'analyze-from').element.value).toBe('2026-01-02');
  });

  it('loses nothing on the way and saves all the tabs with one Salvar', async () => {
    const wrapper = await mountDialog({
      agents: [curator(), auditor({ enabled: false })],
    });
    expect(status(wrapper)).toContain('todas as abas');
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();
    await get(wrapper, 'ai-team-curator-daily-limit').setValue(20);
    await get(wrapper, 'ai-team-curator-switch-partner_enabled').trigger(
      'click'
    );
    await openTab(wrapper, 'learn');
    await wrapper.get('#ai-team-instructions-curator').setValue('Preços');
    await openTab(wrapper, 'evaluate');
    await get(wrapper, 'audit-run-at').setValue('22:15');
    await wrapper.get('#ai-team-instructions-auditor').setValue('Protocolo');
    await openTab(wrapper, 'general');
    expect(get(wrapper, 'ai-team-curator-daily-limit').element.value).toBe(
      '20'
    );
    // The footer names what is not saved, from any tab.
    expect(status(wrapper)).toContain('Geral, Aprender, Avaliar');

    await save(wrapper);
    expect(AiTeamAgentsAPI.update.mock.calls).toEqual([
      ['curator', { custom_instructions: 'Preços', learning_daily_limit: 20 }],
      ['auditor', { enabled: true, custom_instructions: 'Protocolo' }],
    ]);
    expect(CrmAiAuditAPI.update).toHaveBeenCalledTimes(1);
    const [params] = CrmAiAuditAPI.update.mock.calls[0];
    expect(params).toMatchObject({ run_at: '22:15', audience: 'both' });
    // The switch goes only through the agent.
    expect(params).not.toHaveProperty('enabled');
    expect(mocks.dialog).toEqual(['open', 'close']);
  });

  it('chooses whether it asks for approval or saves alone, and learns on each resolved conversation', async () => {
    const wrapper = await mountDialog({
      agents: [
        curator({
          autonomy: 'suggest',
          autonomies: ['suggest', 'auto'],
          learning: {
            ...curator().learning,
            schedules: ['resolve', 'daily', 'on_demand'],
            daily: { per_conversation_cents: 0.4 },
          },
        }),
        auditor(),
      ],
    });
    expect(get(wrapper, 'ai-team-curator-save-mode').text()).toContain(
      'Salvar sozinho'
    );
    expect(find(wrapper, 'ai-team-curator-resolve-cost').exists()).toBe(false);
    await get(wrapper, 'ai-team-curator-save-mode-auto').setValue();
    await get(wrapper, 'ai-team-curator-schedule-resolve').setValue();
    expect(get(wrapper, 'ai-team-curator-resolve-cost').text()).toContain(
      'por conversa resolvida'
    );
    expect(status(wrapper)).toContain('Geral');
    await save(wrapper);
    expect(AiTeamAgentsAPI.update.mock.calls).toEqual([
      ['curator', { autonomy: 'auto', learning_schedule: 'resolve' }],
    ]);
  });

  it('sends nothing of the audit when only Geral changes', async () => {
    const wrapper = await mountDialog();
    await get(wrapper, 'ai-team-curator-switch-enabled').trigger('click');
    await save(wrapper);
    expect(AiTeamAgentsAPI.update.mock.calls).toEqual([
      ['curator', { enabled: false }],
    ]);
    expect(CrmAiAuditAPI.update).not.toHaveBeenCalled();
  });

  it('shows from any tab which one has an error, and takes there', async () => {
    const wrapper = await mountDialog();
    await get(wrapper, 'ai-team-curator-daily-limit').setValue(0);
    await openTab(wrapper, 'about');
    expect(tab(wrapper, 'general').text()).toBe(
      'Geral, tem algo para corrigir'
    );
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();
    await get(wrapper, 'ai-team-save-problem-general').trigger('click');
    await flushPromises();
    expect(shown(wrapper)).toEqual(['general']);
    expect(document.activeElement.dataset.testid).toBe(
      'ai-team-curator-daily-limit'
    );
    await save(wrapper);
    expect(AiTeamAgentsAPI.update).not.toHaveBeenCalled();
  });

  it('does not save a bad time of the audit', async () => {
    const wrapper = await mountDialog();
    await openTab(wrapper, 'evaluate');
    await get(wrapper, 'audit-run-at').setValue('');
    expect(find(wrapper, 'audit-run-at-invalid').exists()).toBe(true);
    await openTab(wrapper, 'general');
    expect(find(wrapper, 'ai-team-save-problem-evaluate').exists()).toBe(true);
    await save(wrapper);
    expect(CrmAiAuditAPI.update).not.toHaveBeenCalled();
  });

  it('does not turn Avaliar on without an active criterion, and says where', async () => {
    CrmAiAuditAPI.show.mockResolvedValue({
      data: setup({ enabled: false }, { criteria: [] }),
    });
    const wrapper = await mountDialog({
      agents: [curator(), auditor({ enabled: false })],
    });
    expect(find(wrapper, 'ai-team-curator-needs-criteria').exists()).toBe(
      false
    );
    await get(wrapper, 'ai-team-curator-switch-partner_enabled').trigger(
      'click'
    );
    expect(find(wrapper, 'ai-team-curator-needs-criteria').exists()).toBe(true);
    expect(find(wrapper, 'ai-team-save-problem-evaluate').exists()).toBe(true);
    await save(wrapper);
    expect(AiTeamAgentsAPI.update).not.toHaveBeenCalled();
  });

  it('keeps what was not saved when one part fails, and sends only that again', async () => {
    const wrapper = await mountDialog();
    await get(wrapper, 'ai-team-curator-daily-limit').setValue(20);
    await get(wrapper, 'audit-run-at').setValue('22:15');
    CrmAiAuditAPI.update.mockRejectedValueOnce(new Error('offline'));
    await save(wrapper);
    expect(mocks.dialog).toEqual(['open']);
    expect(status(wrapper)).toContain('Avaliar');
    expect(status(wrapper)).not.toContain('Geral');
    expect(get(wrapper, 'audit-run-at').element.value).toBe('22:15');
    await save(wrapper);
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledTimes(1);
    expect(CrmAiAuditAPI.update).toHaveBeenCalledTimes(2);
    expect(mocks.dialog).toEqual(['open', 'close']);
  });

  it('does not close over a criterion being written', async () => {
    const wrapper = await mountDialog();
    await get(wrapper, 'audit-criterion-add').trigger('click');
    await openTab(wrapper, 'general');
    expect(find(wrapper, 'ai-team-save-writing').exists()).toBe(true);
    await get(wrapper, 'ai-team-curator-daily-limit').setValue(20);
    await save(wrapper);
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledTimes(1);
    expect(useAlert).toHaveBeenCalled();
    expect(mocks.dialog).toEqual(['open']);
    expect(shown(wrapper)).toEqual(['evaluate']);
  });

  it('opens in the tab of the address, also while it is open', async () => {
    const wrapper = await mountDialog({ query: { configurar: 'auditor' } });
    expect(shown(wrapper)).toEqual(['evaluate']);
    await get(wrapper, 'audit-run-at').setValue('22:15');
    route.query = { configurar: 'curator', aba: 'analisar' };
    await nextTick();
    await flushPromises();
    expect(shown(wrapper)).toEqual(['analyze']);
    // Another link does not throw away what was typed.
    expect(get(wrapper, 'audit-run-at').element.value).toBe('22:15');
    expect(mocks.dialog).toEqual(['open']);
  });

  it.each([
    [{ configurar: 'curator', aba: 'aprender' }, 'learn'],
    [{ configurar: 'curator', aba: 'como-funciona' }, 'about'],
    [{ configurar: 'curator', aba: 'qualquer' }, 'general'],
  ])('reads the address %o', async (query, key) => {
    const wrapper = await mountDialog({ query });
    expect(shown(wrapper)).toEqual([key]);
  });

  it('has no Avaliar without the Auditor', async () => {
    const wrapper = await mountDialog({
      query: { configurar: 'curator', aba: 'avaliar' },
      agents: [curator()],
    });
    expect(find(wrapper, 'ai-team-curator-tab-evaluate').exists()).toBe(false);
    expect(shown(wrapper)).toEqual(['general']);
  });
});
