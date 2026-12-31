import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { reactive } from 'vue';
import { withFullI18n } from 'test-i18n';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import AiTeamBrainSetup from '../components/AiTeamBrainSetup.vue';

withFullI18n('pt_BR');
// The route is shared: an old card left mounted would react to it.
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ dialog: [] }));
const route = reactive({ name: 'crm_ai_knowledge', query: {} });
const router = { replace: vi.fn(), push: vi.fn() };
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => route,
  useRouter: () => router,
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
// The real dialog uses <dialog>.showModal(): the stub keeps its slot and its
// buttons, and says when it opens and closes.
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: [
      'title',
      'description',
      'showConfirmButton',
      'confirmButtonLabel',
      'cancelButtonLabel',
      'disableConfirmButton',
    ],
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
    // Like the real one, a form: sending it is the Salvar.
    template: `<form v-if="isOpen" data-testid="dialog" @submit.prevent="$emit('confirm')"><h2>{{ title }}</h2><p>{{ description }}</p><slot /><slot name="footer"><button type="button" data-testid="dialog-cancel" @click="close">{{ cancelButtonLabel }}</button><button v-if="showConfirmButton" type="button" data-testid="dialog-save" :disabled="disableConfirmButton" @click="$emit('confirm')">{{ confirmButtonLabel }}</button></slot></form>`,
  },
}));
// "Analisar conversas" has its own spec.
vi.mock('../components/AiTeamCuratorAnalyze.vue', () => ({
  default: {
    props: ['enabled', 'limit', 'limitValid'],
    template:
      '<div data-testid="curator-analyze" :data-enabled="String(enabled)" :data-limit="String(limit)" :data-limit-valid="String(limitValid)" />',
  },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/crmAiTeam', () => ({
  AiTeamAgentsAPI: { get: vi.fn(), update: vi.fn() },
}));

const RULES = {
  curator: [
    'central_curator',
    'suggests_only',
    'curator_reads',
    'uses_ai_budget',
    'never_sends',
    'who',
  ],
};

const agent = (kind, extra = {}) => ({
  kind,
  rules: RULES[kind] || [],
  enabled: true,
  autonomy: 'suggest',
  daily_limit: null,
  monthly_limit: null,
  business_hours_only: true,
  available: false,
  acts: true,
  permission: 'contact_edit',
  allowed: true,
  instructions: false,
  custom_instructions: '',
  max_instructions: 2000,
  ...extra,
});

const auditor = (extra = {}) =>
  agent('auditor', {
    available: true,
    acts: false,
    chat: false,
    enabled: false,
    instructions: true,
    permission: 'administrator',
    ...extra,
  });

const curator = (extra = {}) =>
  agent('curator', {
    available: true,
    acts: false,
    suggests: true,
    enabled: true,
    permission: 'administrator',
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

const shows = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`).exists();
const withAgents = list =>
  AiTeamAgentsAPI.get.mockResolvedValue({
    data: { ai_ready: true, payload: list },
  });
const mountBrain = async () => {
  const wrapper = mount(AiTeamBrainSetup, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};
const card = wrapper => wrapper.get('[data-testid="brain-setup"]');
// The Curador has its own footer, one Salvar for all its tabs: a submit.
const saveAll = async wrapper => {
  await wrapper.get('[data-testid="dialog"]').trigger('submit');
  await flushPromises();
};
const saveAllButton = wrapper =>
  wrapper.get('[data-testid="ai-team-curator-save"]');
const openTab = (wrapper, tab) =>
  wrapper.get(`[data-testid="ai-team-curator-tab-${tab}"]`).trigger('click');

describe('AiTeamBrainSetup', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.dialog = [];
    route.query = {};
  });

  it('shows how the Curador is set, with its switch and buttons', async () => {
    withAgents([curator()]);
    const wrapper = await mountBrain();
    const box = card(wrapper);
    expect(box.text()).toContain('IA do Cérebro');
    expect(box.text()).toContain('Aprendizado ligado');
    expect(box.text()).toContain('Todo dia, até 10 conversas');
    expect(box.text()).toContain('Pede aprovação');
    expect(box.get('[role="switch"]').attributes('aria-checked')).toBe('true');
    expect(mocks.dialog).toEqual([]);

    await box
      .get('[data-testid="ai-team-curator-analyze-open"]')
      .trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { configurar: 'curator', parte: 'analisar' },
    });
    await box.get('[data-testid="brain-setup-open"]').trigger('click');
    expect(router.push).toHaveBeenLastCalledWith({
      query: { configurar: 'curator', parte: undefined },
    });
  });

  it('says when it saves what it learns on its own', async () => {
    withAgents([curator({ autonomy: 'auto' })]);
    const wrapper = await mountBrain();
    expect(card(wrapper).text()).toContain('Salva sozinho');
  });

  it('turns "Aprender com as conversas" on from its switch', async () => {
    withAgents([curator({ enabled: false })]);
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: curator({ enabled: true }),
    });
    const wrapper = await mountBrain();
    await card(wrapper).get('[role="switch"]').trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('curator', {
      enabled: true,
    });
    expect(card(wrapper).text()).toContain('Aprendizado ligado');
    expect(wrapper.emitted('changed')).toHaveLength(1);
  });

  it('shows nothing when the account has no Curador', async () => {
    withAgents([]);
    const wrapper = await mountBrain();
    expect(shows(wrapper, 'brain-setup')).toBe(false);
  });

  it('offers to try again when it could not read the setup', async () => {
    AiTeamAgentsAPI.get.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountBrain();
    expect(shows(wrapper, 'brain-setup-error')).toBe(true);
    withAgents([curator()]);
    await wrapper.get('[data-testid="brain-setup-retry"]').trigger('click');
    await flushPromises();
    expect(shows(wrapper, 'brain-setup')).toBe(true);
  });

  it('has the analysis, the rules and the reading settings in the Curador dialog', async () => {
    withAgents([curator()]);
    route.query = { configurar: 'curator' };
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: curator({
        learning: { ...curator().learning, schedule: 'on_demand' },
      }),
    });
    const wrapper = await mountBrain();
    expect(mocks.dialog).toEqual(['open']);
    const dialog = wrapper.get('[data-testid="dialog"]');
    // It counts the conversations only when its tab opens.
    expect(shows(wrapper, 'curator-analyze')).toBe(false);
    await openTab(wrapper, 'analyze');
    expect(
      dialog.get('[data-testid="curator-analyze"]').attributes()
    ).toMatchObject({ 'data-enabled': 'true' });
    expect(dialog.text()).toContain('Lê só as conversas que mudaram');
    expect(dialog.text()).toContain('3 sugestões esperando revisão');
    expect(saveAllButton(wrapper).attributes('disabled')).toBeDefined();

    await dialog
      .get('[data-testid="ai-team-curator-schedule-on_demand"]')
      .setValue(true);
    await dialog
      .get('[data-testid="ai-team-curator-confirm-cents"]')
      .setValue('2,50');
    await saveAll(wrapper);
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('curator', {
      learning_schedule: 'on_demand',
      learning_confirm_cents: 250,
    });
    // Closing takes ?configurar= off and reads the cards again.
    expect(router.replace).toHaveBeenCalledWith({
      query: { configurar: undefined, parte: undefined },
    });
  });

  it('has one limit for everything it reads, also for the analysis of a period', async () => {
    withAgents([curator()]);
    route.query = { configurar: 'curator' };
    const wrapper = await mountBrain();
    const dialog = wrapper.get('[data-testid="dialog"]');
    await openTab(wrapper, 'analyze');
    const analyze = () =>
      dialog.get('[data-testid="curator-analyze"]').attributes();
    expect(dialog.findAll('input[type="number"]')).toHaveLength(1);
    expect(
      dialog.get('[data-testid="ai-team-curator-limit-help"]').text()
    ).toContain('Vale para tudo');
    expect(analyze()).toMatchObject({ 'data-limit': '10' });

    const limit = dialog.get('[data-testid="ai-team-curator-daily-limit"]');
    await limit.setValue('40');
    expect(analyze()).toMatchObject({
      'data-limit': '40',
      'data-limit-valid': 'true',
    });
    await limit.setValue('500');
    expect(analyze()).toMatchObject({ 'data-limit-valid': 'false' });

    // It also counts when it reads only on request.
    await dialog
      .get('[data-testid="ai-team-curator-schedule-on_demand"]')
      .setValue(true);
    expect(limit.attributes('disabled')).toBeUndefined();
    await dialog
      .get('[data-testid="ai-team-curator-daily-all"]')
      .setValue(true);
    expect(analyze()).toMatchObject({
      'data-limit': 'null',
      'data-limit-valid': 'true',
    });
  });

  it('does not save a limit out of range', async () => {
    withAgents([curator()]);
    route.query = { configurar: 'curator' };
    const wrapper = await mountBrain();
    const dialog = wrapper.get('[data-testid="dialog"]');
    await dialog
      .get('[data-testid="ai-team-curator-daily-limit"]')
      .setValue('500');
    expect(shows(wrapper, 'ai-team-curator-invalid')).toBe(true);
    expect(saveAllButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('reads all the conversations of the day unless a limit is chosen', async () => {
    const daily = {
      average_per_day: 120,
      conversations_per_day: 120,
      per_conversation_cents: 1.24,
      daily_cents: 148.8,
      monthly_cents: 4464,
      last_round: {
        cost_cents: 150.2,
        conversations: 118,
        reviews: 0,
        finished_at: '2026-12-25T03:10:00Z',
      },
    };
    withAgents([
      curator({
        learning: { ...curator().learning, daily_limit: null, daily },
      }),
    ]);
    route.query = { configurar: 'curator' };
    AiTeamAgentsAPI.update.mockResolvedValue({ data: curator() });
    const wrapper = await mountBrain();
    const dialog = wrapper.get('[data-testid="dialog"]');
    const field = () =>
      dialog.get('[data-testid="ai-team-curator-daily-limit"]');
    expect(
      dialog.get('[data-testid="ai-team-curator-daily-all"]').element.checked
    ).toBe(true);
    expect(field().attributes('disabled')).toBeDefined();
    expect(saveAllButton(wrapper).attributes('disabled')).toBeDefined();
    const cost = dialog
      .get('[data-testid="ai-team-curator-daily-cost"]')
      .text();
    expect(cost).toContain('120');
    expect(cost).toContain('118');

    await dialog
      .get('[data-testid="ai-team-curator-daily-max"]')
      .setValue(true);
    await field().setValue(30);
    await saveAll(wrapper);
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('curator', {
      learning_daily_limit: 30,
    });
  });

  it('says when the last round left conversations out and how many suggestions wait', async () => {
    const withRound = (stopped, pending) =>
      curator({
        learning: {
          ...curator().learning,
          pending,
          daily: {
            average_per_day: 120,
            conversations_per_day: 10,
            per_conversation_cents: 1,
            daily_cents: 10,
            monthly_cents: 300,
            last_round: {
              cost_cents: 10,
              conversations: 10,
              finished_at: '2026-12-25T03:10:00Z',
              stopped,
            },
          },
        },
      });
    withAgents([withRound('daily_limit', 87)]);
    route.query = { configurar: 'curator' };
    let wrapper = await mountBrain();
    expect(
      wrapper.get('[data-testid="ai-team-curator-round-stopped"]').text()
    ).toContain('sobraram conversas do dia');
    const pending = wrapper.get('[data-testid="ai-team-curator-pending"]');
    expect(pending.text()).toContain('87 sugestões esperando revisão.');
    expect(pending.text()).toContain('Ver sugestões');

    wrapper.unmount();
    withAgents([withRound('unauthorized', 0)]);
    wrapper = await mountBrain();
    expect(
      wrapper.get('[data-testid="ai-team-curator-round-stopped"]').text()
    ).toContain('recusou a key desta conta');

    wrapper.unmount();
    withAgents([withRound('no_answer', 0)]);
    wrapper = await mountBrain();
    expect(
      wrapper.get('[data-testid="ai-team-curator-round-stopped"]').text()
    ).toContain('O que faltou será lido na próxima rodada.');

    wrapper.unmount();
    withAgents([withRound(null, 0)]);
    wrapper = await mountBrain();
    expect(shows(wrapper, 'ai-team-curator-round-stopped')).toBe(false);
    expect(wrapper.get('[data-testid="ai-team-curator-pending"]').text()).toBe(
      'Nenhuma sugestão esperando revisão.'
    );
  });

  it('counts one conversation a day in the singular and names the two parts', async () => {
    withAgents([
      curator({
        learning: {
          ...curator().learning,
          daily_limit: 1,
          daily: {
            average_per_day: 1,
            conversations_per_day: 1,
            per_conversation_cents: 0.06,
            daily_cents: 0.06,
            monthly_cents: 1.79,
            last_round: {
              cost_cents: 0.06,
              conversations: 1,
              finished_at: '2026-12-25T03:10:00Z',
              stopped: null,
            },
          },
        },
      }),
    ]);
    route.query = { configurar: 'curator' };
    const wrapper = await mountBrain();
    const cost = wrapper
      .get('[data-testid="ai-team-curator-daily-cost"]')
      .text();
    expect(cost).toContain('Considera 1 conversa por dia');
    expect(cost).toContain('mesmo com Aprender e Avaliar ligados');
    expect(cost).toContain('1 conversa lida');
    expect(wrapper.text()).toContain('Todo dia, até 1 conversa');
    expect(wrapper.text()).not.toMatch(/\b1 conversas/);
  });

  it('turns a saved limit into all the conversations of the day', async () => {
    withAgents([curator()]);
    route.query = { configurar: 'curator' };
    AiTeamAgentsAPI.update.mockResolvedValue({ data: curator() });
    const wrapper = await mountBrain();
    const dialog = wrapper.get('[data-testid="dialog"]');
    expect(
      dialog.get('[data-testid="ai-team-curator-daily-max"]').element.checked
    ).toBe(true);
    await dialog
      .get('[data-testid="ai-team-curator-daily-all"]')
      .setValue(true);
    await saveAll(wrapper);
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('curator', {
      learning_daily_limit: null,
    });
  });

  it('warns in the dialog when the Curador is off', async () => {
    withAgents([curator({ enabled: false })]);
    route.query = { configurar: 'curator' };
    const wrapper = await mountBrain();
    expect(wrapper.get('[data-testid="ai-team-curator-off"]').text()).toContain(
      'Aprender está desligado'
    );
  });

  it('lets only administrators change the Curador', async () => {
    withAgents([curator({ allowed: false })]);
    route.query = { configurar: 'curator' };
    const wrapper = await mountBrain();
    const box = card(wrapper);
    expect(mocks.dialog).toEqual([]);
    expect(box.get('[role="switch"]').attributes('disabled')).toBeDefined();
    expect(shows(wrapper, 'ai-team-curator-analyze-open')).toBe(false);

    await box.get('[data-testid="brain-setup-open"]').trigger('click');
    await flushPromises();
    expect(router.push).not.toHaveBeenCalled();
    expect(shows(wrapper, 'ai-team-curator-setup')).toBe(false);
    expect(shows(wrapper, 'dialog-save')).toBe(false);
    expect(shows(wrapper, 'ai-team-curator-save')).toBe(false);
    expect(wrapper.find('[role="tab"]').exists()).toBe(false);
  });

  // The Auditor reads with the Curador and is set up on Avaliações.
  const merged = (extra = {}) => auditor({ merged_into: 'curator', ...extra });

  it('says whether the same reading gives the scores, and where to set it', async () => {
    withAgents([curator(), merged({ enabled: true })]);
    route.query = { configurar: 'curator' };
    const wrapper = await mountBrain();
    const line = wrapper.get('[data-testid="ai-team-curator-evaluate"]');
    expect(line.text()).toContain('Avaliar está ligado');
    expect(line.text()).toContain('Configurar em Avaliações');
  });

  it('saves only the Curador, never the Auditor', async () => {
    withAgents([curator({ instructions: true }), merged()]);
    route.query = { configurar: 'curator' };
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: curator({ instructions: true }),
    });
    const wrapper = await mountBrain();
    expect(shows(wrapper, 'ai-team-instructions-auditor')).toBe(false);
    await wrapper
      .get('#ai-team-instructions-curator')
      .setValue('[TESTE] Aprenda os preços');
    await saveAll(wrapper);
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledTimes(1);
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('curator', {
      custom_instructions: '[TESTE] Aprenda os preços',
    });
    expect(mocks.dialog).toEqual(['open', 'close']);
    expect(wrapper.emitted('changed')).toHaveLength(1);
  });
});
