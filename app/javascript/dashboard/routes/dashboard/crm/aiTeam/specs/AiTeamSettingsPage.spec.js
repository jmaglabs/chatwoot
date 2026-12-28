import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { reactive } from 'vue';
import { withFullI18n } from 'test-i18n';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import AiTeamSettingsPage from '../pages/AiTeamSettingsPage.vue';

withFullI18n('pt_BR');
// The route is shared: an old page left mounted would react to it.
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ dialog: [] }));
const route = reactive({ name: 'crm_ai_team_settings', query: {} });
const router = { replace: vi.fn(), push: vi.fn() };
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => route,
  useRouter: () => router,
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
vi.mock('dashboard/api/crmAiAudit', () => ({ default: { show: vi.fn() } }));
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
// The criteria and the schedule save on their own (their own specs).
vi.mock('../../aiAgents/components/AiAuditCriteria.vue', () => ({
  default: {
    props: ['criteria'],
    template:
      '<div data-testid="criteria"><form data-testid="criterion-form" @submit.prevent><input data-testid="criterion-name" /></form></div>',
  },
}));
vi.mock('../../aiAgents/components/AiAuditSettings.vue', () => ({
  default: {
    props: ['data', 'showEstimate'],
    emits: ['saved'],
    template:
      '<div data-testid="setup-settings" :data-estimate="String(showEstimate)"><input data-testid="setup-limit" /><button type="button" data-testid="setup-saved" @click="$emit(\'saved\', { setting: { enabled: true }, criteria: [] })" /></div>',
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
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<main><h1>{{ title }}</h1><slot /></main>',
  },
}));
vi.mock('../components/AiTeamTabs.vue', () => ({
  default: { template: '<nav />' },
}));

// The "Regras fixas" as Crm::AiTeam::Catalog.rules sends them.
const RULES = {
  analyst: [
    'central_analyst',
    'reads_only',
    'totals_only',
    'uses_ai',
    'never_sends',
    'who',
  ],
  prospector: [
    'central_prospector',
    'alone_prospector',
    'serper',
    'autonomies',
    'never_sends',
    'who',
  ],
  qualifier: [
    'central_qualifier',
    'alone_qualifier',
    'uses_ai',
    'autonomies',
    'first_contact',
    'who',
  ],
  supervisor: [
    'central_supervisor',
    'suggests_only',
    'no_ai',
    'never_sends',
    'who',
  ],
  builder: [
    'central_builder',
    'alone_builder',
    'uses_ai',
    'autonomies',
    'never_builder',
    'who',
  ],
  curator: [
    'central_curator',
    'suggests_only',
    'curator_reads',
    'uses_ai_budget',
    'never_sends',
    'who',
  ],
  auditor: [
    'daily_audit',
    'rates_only',
    'auditor_learns',
    'uses_ai',
    'never_sends',
    'admins_only',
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

const card = (wrapper, kind) =>
  wrapper.get(`[data-testid="ai-team-agent-${kind}"]`);
const shows = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`).exists();
const AGENTS = () => [
  agent('prospector'),
  agent('analyst', {
    available: true,
    acts: false,
    permission: 'report_manage',
    instructions: true,
  }),
  agent('supervisor', {
    available: true,
    acts: false,
    suggests: true,
    permission: 'attendance_view',
  }),
];
const withAgents = list =>
  AiTeamAgentsAPI.get.mockResolvedValue({
    data: { ai_ready: true, payload: list },
  });

const mountPage = async () => {
  const wrapper = mount(AiTeamSettingsPage, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

const qualifier = (extra = {}) =>
  agent('qualifier', {
    available: true,
    instructions: true,
    permission: 'contact_view,contact_edit',
    ...extra,
  });
const openDetails = async (wrapper, kind) => {
  await wrapper.get(`[data-testid="ai-team-open-${kind}"]`).trigger('click');
  await flushPromises();
  return wrapper.get('[data-testid="dialog"]');
};
const saveButton = wrapper => wrapper.get('[data-testid="dialog-save"]');
// The Curador has its own footer, one Salvar for all its tabs: a submit.
const saveAll = async wrapper => {
  await wrapper.get('[data-testid="dialog"]').trigger('submit');
  await flushPromises();
};
const saveAllButton = wrapper =>
  wrapper.get('[data-testid="ai-team-curator-save"]');
const openTab = (wrapper, tab) =>
  wrapper.get(`[data-testid="ai-team-curator-tab-${tab}"]`).trigger('click');

describe('AiTeamSettingsPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.dialog = [];
    route.query = {};
    withAgents(AGENTS());
    CrmAiAuditAPI.show.mockResolvedValue({
      data: { setting: { enabled: false }, criteria: [] },
    });
  });

  it('shows short cards in order: switch, summary and details button', async () => {
    const wrapper = await mountPage();
    // The header is the one of every tab; the text of Agentes is under it.
    expect(wrapper.get('h1').text()).toBe('Equipe de IA');
    expect(wrapper.get('[data-testid="ai-team-intro"]').text()).toContain(
      'Ligue os agentes'
    );
    const cards = wrapper.findAll('[data-testid^="ai-team-agent-"]');
    expect(cards.map(item => item.attributes('data-testid'))).toEqual([
      'ai-team-agent-analyst',
      'ai-team-agent-prospector',
      'ai-team-agent-supervisor',
    ]);
    const [analyst, prospector, supervisor] = cards;
    expect(analyst.text()).toContain('Só leitura');
    expect(analyst.text()).toContain('Sem instruções personalizadas');
    expect(analyst.text()).toContain('Ver detalhes e editar');
    expect(prospector.text()).toContain('Em breve');
    expect(prospector.find('[role="switch"]').exists()).toBe(false);
    expect(shows(wrapper, 'ai-team-open-prospector')).toBe(false);
    expect(supervisor.text()).toContain('Só sugere');
    expect(supervisor.text()).toContain('Regras fixas');
    // Nothing to edit: the details only.
    expect(supervisor.text()).toContain('Ver detalhes');
    expect(supervisor.text()).not.toContain('Ver detalhes e editar');
    // The editing is in the dialog, not on the cards.
    expect(wrapper.find('textarea').exists()).toBe(false);
    expect(wrapper.find('fieldset').exists()).toBe(false);
    expect(wrapper.text()).not.toContain('Quem pode pedir');
  });

  it('switches an agent off at once', async () => {
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: agent('analyst', { available: true, acts: false, enabled: false }),
    });
    const wrapper = await mountPage();
    await card(wrapper, 'analyst').get('[role="switch"]').trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('analyst', {
      enabled: false,
    });
  });

  it('opens the details of an agent in a dialog', async () => {
    const wrapper = await mountPage();
    const dialog = await openDetails(wrapper, 'analyst');
    expect(mocks.dialog).toEqual(['open']);
    expect(dialog.text()).toContain('Analista');
    expect(dialog.text()).toContain('Responde perguntas sobre os números');
    expect(dialog.text()).toContain('Quem pode pedir');
    expect(dialog.text()).toContain('funções com Relatórios');
    expect(dialog.text()).toContain('Só leitura: responde perguntas');
    expect(dialog.text()).toContain('Lista de bloqueio');
    expect(dialog.find('textarea').exists()).toBe(true);
    expect(dialog.text()).toContain('Cancelar');
    // Nothing changed yet: nothing to save.
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('sums up the fixed rules of the agent before what can be edited', async () => {
    const wrapper = await mountPage();
    const dialog = await openDetails(wrapper, 'analyst');
    const rules = dialog.get('[data-testid="ai-team-rules"]');
    expect(rules.text()).toContain('O que este agente faz (regras fixas)');
    expect(rules.text()).toContain('ninguém edita estas regras');
    expect(
      rules
        .findAll('li')
        .map(item =>
          item.attributes('data-testid').replace('ai-team-rule-', '')
        )
    ).toEqual(RULES.analyst);
    expect(rules.text()).toContain('nunca o texto das conversas');
    expect(rules.text()).toContain('Nunca envia nada a clientes');
    expect(dialog.get('[data-testid="ai-team-rule-who"]').text()).toBe(
      'Quem pode pedir: administradores e funções com Relatórios.'
    );
    // The Instruções personalizadas come after and say they are the editable part.
    const instructions = dialog.get(
      '[data-testid="ai-team-instructions-analyst"]'
    );
    expect(instructions.text()).toContain('Você pode editar');
    expect(dialog.html().indexOf('ai-team-rules')).toBeLessThan(
      dialog.html().indexOf('ai-team-instructions-analyst')
    );
  });

  it('lists the autonomies the agent may have and leaves out unknown rules', async () => {
    withAgents([
      agent('builder', {
        available: true,
        instructions: true,
        permission: 'ai_agent_manage',
        autonomies: ['suggest', 'limited'],
        rules: [...RULES.builder, 'a_rule_of_a_newer_version'],
      }),
    ]);
    const wrapper = await mountPage();
    const dialog = await openDetails(wrapper, 'builder');
    expect(dialog.get('[data-testid="ai-team-rule-autonomies"]').text()).toBe(
      'Autonomias possíveis: Só sugere, Age com limite.'
    );
    expect(
      dialog.get('[data-testid="ai-team-rule-never_builder"]').text()
    ).toContain('nunca escreve a clientes');
    expect(dialog.findAll('[data-testid^="ai-team-rule-"]')).toHaveLength(6);
    expect(dialog.text()).not.toContain('A_RULE_OF_A_NEWER_VERSION');
  });

  it('shows no rules section when the API sends none', async () => {
    withAgents([agent('analyst', { available: true, acts: false, rules: [] })]);
    const wrapper = await mountPage();
    const dialog = await openDetails(wrapper, 'analyst');
    expect(dialog.find('[data-testid="ai-team-rules"]').exists()).toBe(false);
  });

  it('saves the autonomy and the limits only on Salvar, in one request', async () => {
    withAgents([qualifier()]);
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: qualifier({ autonomy: 'limited', daily_limit: 5 }),
    });
    const wrapper = await mountPage();
    expect(card(wrapper, 'qualifier').text()).toContain('Só sugere');
    const dialog = await openDetails(wrapper, 'qualifier');
    // Only suggesting: no limits to fill.
    expect(shows(wrapper, 'ai-team-daily-limit')).toBe(false);
    await dialog.get('input[value="limited"]').setValue(true);
    await dialog.get('[data-testid="ai-team-daily-limit"]').setValue('5');
    expect(AiTeamAgentsAPI.update).not.toHaveBeenCalled();

    await saveButton(wrapper).trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledTimes(1);
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('qualifier', {
      autonomy: 'limited',
      daily_limit: 5,
    });
    expect(shows(wrapper, 'dialog')).toBe(false);
    expect(card(wrapper, 'qualifier').text()).toContain('Age com limite');
  });

  it('offers the Criador de agentes only Só sugere and Age com limite', async () => {
    withAgents([
      agent('builder', {
        available: true,
        instructions: true,
        permission: 'ai_agent_manage',
        autonomies: ['suggest', 'limited'],
      }),
    ]);
    const wrapper = await mountPage();
    expect(card(wrapper, 'builder').text()).toContain('Criador de agentes');
    const dialog = await openDetails(wrapper, 'builder');
    expect(dialog.text()).toContain('funções com Agentes de IA');
    expect(
      dialog.findAll('input[type="radio"]').map(input => input.element.value)
    ).toEqual(['suggest', 'limited']);
    expect(dialog.text()).toContain('Salva sozinho só rascunhos');
  });

  it('keeps the autonomy fixed while the agent is off', async () => {
    withAgents([qualifier({ enabled: false })]);
    const wrapper = await mountPage();
    const dialog = await openDetails(wrapper, 'qualifier');
    expect(dialog.get('fieldset').attributes('disabled')).toBeDefined();
    expect(dialog.text()).toContain('Ligue o agente no cartão');
  });

  it('drops the changes on Cancelar', async () => {
    withAgents([qualifier({ custom_instructions: '[TESTE] Salvo.' })]);
    const wrapper = await mountPage();
    let dialog = await openDetails(wrapper, 'qualifier');
    await dialog.get('textarea').setValue('[TESTE] Não salvo.');
    await wrapper.get('[data-testid="dialog-cancel"]').trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).not.toHaveBeenCalled();
    expect(shows(wrapper, 'dialog')).toBe(false);

    dialog = await openDetails(wrapper, 'qualifier');
    expect(dialog.get('textarea').element.value).toBe('[TESTE] Salvo.');
  });

  it('saves the Instruções personalizadas', async () => {
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: agent('analyst', {
        available: true,
        acts: false,
        instructions: true,
        custom_instructions: '[TESTE] Responda em tópicos.',
      }),
    });
    const wrapper = await mountPage();
    const dialog = await openDetails(wrapper, 'analyst');
    expect(shows(wrapper, 'ai-team-instructions-reset')).toBe(false);
    await dialog.get('textarea').setValue('  [TESTE] Responda em tópicos.  ');
    expect(
      dialog.get('[data-testid="ai-team-instructions-count"]').text()
    ).toBe('28 de 2000 caracteres');
    await saveButton(wrapper).trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('analyst', {
      custom_instructions: '  [TESTE] Responda em tópicos.  ',
    });
    expect(card(wrapper, 'analyst').text()).toContain(
      'Com instruções personalizadas'
    );
  });

  it('goes back to the default with an empty text', async () => {
    withAgents([
      qualifier({ custom_instructions: '[TESTE] Dê nota alta a clínicas.' }),
    ]);
    AiTeamAgentsAPI.update.mockResolvedValue({ data: qualifier() });
    const wrapper = await mountPage();
    const dialog = await openDetails(wrapper, 'qualifier');
    expect(dialog.get('textarea').element.value).toBe(
      '[TESTE] Dê nota alta a clínicas.'
    );
    await dialog
      .get('[data-testid="ai-team-instructions-reset"]')
      .trigger('click');
    expect(dialog.get('textarea').element.value).toBe('');
    expect(AiTeamAgentsAPI.update).not.toHaveBeenCalled();
    await saveButton(wrapper).trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('qualifier', {
      custom_instructions: '',
    });
    expect(card(wrapper, 'qualifier').text()).toContain(
      'Sem instruções personalizadas'
    );
  });

  it('does not save a text over the limit', async () => {
    const wrapper = await mountPage();
    const dialog = await openDetails(wrapper, 'analyst');
    await dialog.get('textarea').setValue('a'.repeat(2001));
    expect(
      dialog.get('[data-testid="ai-team-instructions-count"]').text()
    ).toBe('Texto acima do limite de 2000 caracteres.');
    expect(saveButton(wrapper).attributes('disabled')).toBeDefined();
  });

  it('keeps the dialog open when the save fails', async () => {
    AiTeamAgentsAPI.update.mockRejectedValue(new Error('offline'));
    const wrapper = await mountPage();
    const dialog = await openDetails(wrapper, 'analyst');
    await dialog.get('textarea').setValue('[TESTE] Texto.');
    await saveButton(wrapper).trigger('click');
    await flushPromises();
    expect(shows(wrapper, 'dialog')).toBe(true);
    expect(dialog.get('textarea').element.value).toBe('[TESTE] Texto.');
  });

  it('says the agents with fixed rules have no instructions', async () => {
    const wrapper = await mountPage();
    const dialog = await openDetails(wrapper, 'supervisor');
    expect(
      dialog.get('[data-testid="ai-team-instructions-fixed-supervisor"]').text()
    ).toContain('regras fixas');
    expect(dialog.text()).toContain('Só sugere: lista o que achou');
    expect(dialog.find('textarea').exists()).toBe(false);
    expect(shows(wrapper, 'dialog-save')).toBe(false);
    expect(wrapper.get('[data-testid="dialog-cancel"]').text()).toBe('Fechar');
  });

  it('shows the Auditor last and opens it through the address', async () => {
    withAgents([...AGENTS(), auditor()]);
    const wrapper = await mountPage();
    const cards = wrapper.findAll('[data-testid^="ai-team-agent-"]');
    expect(cards.at(-1).attributes('data-testid')).toBe(
      'ai-team-agent-auditor'
    );
    const box = card(wrapper, 'auditor');
    expect(box.text()).toContain('Só avalia');
    expect(box.text()).toContain('Sem instruções personalizadas');
    expect(box.get('[role="switch"]').attributes('aria-checked')).toBe('false');

    await box.get('[data-testid="ai-team-open-auditor"]').trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { configurar: 'auditor' },
    });
  });

  it('switches the audit on from the Auditor', async () => {
    withAgents([auditor()]);
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: auditor({ enabled: true }),
    });
    const wrapper = await mountPage();
    await card(wrapper, 'auditor').get('[role="switch"]').trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('auditor', {
      enabled: true,
    });
    expect(
      card(wrapper, 'auditor').get('[role="switch"]').attributes('aria-checked')
    ).toBe('true');
  });

  it('has the criteria and schedule inside the Auditor dialog', async () => {
    withAgents([auditor()]);
    route.query = { configurar: 'auditor' };
    const wrapper = await mountPage();
    expect(mocks.dialog).toEqual(['open']);
    expect(CrmAiAuditAPI.show).toHaveBeenCalledTimes(1);
    const dialog = wrapper.get('[data-testid="dialog"]');
    expect(dialog.text()).toContain('Auditor');
    expect(dialog.text()).toContain('liga ou desliga a auditoria diária');
    // Not asked in the Central: no "Quem pode pedir", no autonomy.
    expect(dialog.text()).not.toContain('Quem pode pedir');
    expect(dialog.find('fieldset').exists()).toBe(false);
    const setup = dialog.get('[data-testid="ai-team-auditor-setup"]');
    expect(setup.text()).toContain('Critérios e horário');
    expect(setup.find('[data-testid="criteria"]').exists()).toBe(true);

    // The switch inside the schedule is the same: the card follows it.
    withAgents([auditor({ enabled: true })]);
    await wrapper.get('[data-testid="setup-saved"]').trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.get).toHaveBeenCalledTimes(2);
    expect(
      card(wrapper, 'auditor').get('[role="switch"]').attributes('aria-checked')
    ).toBe('true');

    await wrapper.get('[data-testid="dialog-cancel"]').trigger('click');
    await flushPromises();
    expect(router.replace).toHaveBeenCalledWith({
      query: { configurar: undefined, aba: undefined },
    });
    expect(AiTeamAgentsAPI.get).toHaveBeenCalledTimes(3);
  });

  it('does not send the instructions from the Critérios e horário', async () => {
    withAgents([auditor({ custom_instructions: '[TESTE] instrução' })]);
    route.query = { configurar: 'auditor' };
    const wrapper = await mountPage();
    const dialog = wrapper.get('[data-testid="dialog"]');
    await dialog.get('textarea').setValue('[TESTE] instrução x');
    expect(saveButton(wrapper).attributes('disabled')).toBeUndefined();

    const enter = selector => {
      const event = new KeyboardEvent('keydown', {
        key: 'Enter',
        bubbles: true,
        cancelable: true,
      });
      dialog.get(selector).element.dispatchEvent(event);
      return event.defaultPrevented;
    };
    // Enter in a field of the schedule does not send the dialog form.
    expect(enter('[data-testid="setup-limit"]')).toBe(true);
    // A criterion being written keeps its Enter, and its submit stays there.
    expect(enter('[data-testid="criterion-name"]')).toBe(false);
    expect(enter('textarea')).toBe(false);
    await dialog.get('[data-testid="criterion-form"]').trigger('submit');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).not.toHaveBeenCalled();
    expect(mocks.dialog).toEqual(['open']);

    // The Salvar of the footer still saves the instructions.
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: auditor({ custom_instructions: '[TESTE] instrução x' }),
    });
    await dialog.trigger('submit');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('auditor', {
      custom_instructions: '[TESTE] instrução x',
    });
  });

  it('lets only administrators change the Auditor', async () => {
    withAgents([auditor({ allowed: false })]);
    route.query = { configurar: 'auditor' };
    const wrapper = await mountPage();
    const box = card(wrapper, 'auditor');
    expect(box.get('[role="switch"]').attributes('disabled')).toBeDefined();
    expect(mocks.dialog).toEqual([]);
    expect(box.text()).not.toContain('Ver detalhes e editar');

    const dialog = await openDetails(wrapper, 'auditor');
    expect(router.push).not.toHaveBeenCalled();
    expect(dialog.get('textarea').attributes('disabled')).toBeDefined();
    expect(shows(wrapper, 'ai-team-auditor-setup')).toBe(false);
    expect(shows(wrapper, 'dialog-save')).toBe(false);
    expect(CrmAiAuditAPI.show).not.toHaveBeenCalled();
  });

  it('shows the Curador with how often it reads and opens it through the address', async () => {
    withAgents([...AGENTS(), curator()]);
    const wrapper = await mountPage();
    const box = card(wrapper, 'curator');
    expect(box.text()).toContain('Curador, Auditor e Treinador');
    expect(box.text()).toContain('Só sugere');
    expect(box.text()).toContain('Todo dia, até 10 conversas');
    expect(box.text()).toContain('Ver detalhes e editar');

    await box
      .get('[data-testid="ai-team-curator-analyze-open"]')
      .trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { configurar: 'curator', aba: 'analisar' },
    });
    await box.get('[data-testid="ai-team-open-curator"]').trigger('click');
    expect(router.push).toHaveBeenCalledTimes(2);
  });

  it('turns "Aprender com as conversas" on from the switch of the Curador', async () => {
    withAgents([curator({ enabled: false })]);
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: curator({ enabled: true }),
    });
    const wrapper = await mountPage();
    await card(wrapper, 'curator').get('[role="switch"]').trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('curator', {
      enabled: true,
    });
  });

  it('has the analysis, the rules and the reading settings in the Curador dialog', async () => {
    withAgents([curator()]);
    route.query = { configurar: 'curator' };
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: curator({
        learning: { ...curator().learning, schedule: 'on_demand' },
      }),
    });
    const wrapper = await mountPage();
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
      query: { configurar: undefined, aba: undefined },
    });
  });

  it('has one limit for everything it reads, also for the analysis of a period', async () => {
    withAgents([curator()]);
    route.query = { configurar: 'curator' };
    const wrapper = await mountPage();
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
    const wrapper = await mountPage();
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
    const wrapper = await mountPage();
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
    let wrapper = await mountPage();
    expect(
      wrapper.get('[data-testid="ai-team-curator-round-stopped"]').text()
    ).toContain('sobraram conversas do dia');
    const pending = wrapper.get('[data-testid="ai-team-curator-pending"]');
    expect(pending.text()).toContain('87 sugestões esperando revisão.');
    expect(pending.text()).toContain('Ver sugestões');

    wrapper.unmount();
    withAgents([withRound('unauthorized', 0)]);
    wrapper = await mountPage();
    expect(
      wrapper.get('[data-testid="ai-team-curator-round-stopped"]').text()
    ).toContain('recusou a key desta conta');

    wrapper.unmount();
    withAgents([withRound('no_answer', 0)]);
    wrapper = await mountPage();
    expect(
      wrapper.get('[data-testid="ai-team-curator-round-stopped"]').text()
    ).toContain('O que faltou será lido na próxima rodada.');

    wrapper.unmount();
    withAgents([withRound(null, 0)]);
    wrapper = await mountPage();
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
    const wrapper = await mountPage();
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
    const wrapper = await mountPage();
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
    const wrapper = await mountPage();
    expect(wrapper.get('[data-testid="ai-team-curator-off"]').text()).toContain(
      'Aprender está desligado'
    );
  });

  it('lets only administrators change the Curador', async () => {
    withAgents([curator({ allowed: false })]);
    route.query = { configurar: 'curator' };
    const wrapper = await mountPage();
    const box = card(wrapper, 'curator');
    expect(mocks.dialog).toEqual([]);
    expect(box.get('[role="switch"]').attributes('disabled')).toBeDefined();
    expect(shows(wrapper, 'ai-team-curator-analyze-open')).toBe(false);

    await openDetails(wrapper, 'curator');
    expect(router.push).not.toHaveBeenCalled();
    expect(shows(wrapper, 'ai-team-curator-setup')).toBe(false);
    expect(shows(wrapper, 'dialog-save')).toBe(false);
    expect(shows(wrapper, 'ai-team-curator-save')).toBe(false);
    expect(wrapper.find('[role="tab"]').exists()).toBe(false);
  });

  describe('the Curador e Auditor (one card for both)', () => {
    const merged = (extra = {}) =>
      auditor({ merged_into: 'curator', ...extra });
    const withBoth = (curatorExtra = {}, auditorExtra = {}) =>
      withAgents([
        curator({ instructions: true, ...curatorExtra }),
        merged(auditorExtra),
      ]);

    it('shows one card with a switch for Aprender and one for Avaliar', async () => {
      withBoth({}, { enabled: false });
      const wrapper = await mountPage();
      expect(shows(wrapper, 'ai-team-agent-auditor')).toBe(false);
      const box = card(wrapper, 'curator');
      expect(box.text()).toContain('Curador, Auditor e Treinador');
      expect(box.findAll('[role="switch"]')).toHaveLength(2);
      expect(box.get('[data-testid="ai-team-part-curator"]').text()).toContain(
        'Aprender'
      );
      expect(box.get('[data-testid="ai-team-part-auditor"]').text()).toContain(
        'Avaliar'
      );
      expect(box.text()).toContain('Todo dia, até 10 conversas');
      expect(box.text()).toContain('Analisar um período');
    });

    it('keeps the Treinador inside the same card, with no switch of its own', async () => {
      withAgents([
        curator({ instructions: true }),
        merged(),
        agent('trainer', {
          available: true,
          acts: false,
          suggests: true,
          chat: false,
          permission: 'administrator',
          merged_into: 'curator',
          own_switch: false,
        }),
      ]);
      const wrapper = await mountPage();
      expect(shows(wrapper, 'ai-team-agent-trainer')).toBe(false);
      expect(shows(wrapper, 'ai-team-part-trainer')).toBe(false);
      const box = card(wrapper, 'curator');
      expect(box.findAll('[role="switch"]')).toHaveLength(2);
      expect(box.text()).toContain('respostas rápidas');
    });

    it('switches Avaliar (the audit) on from the card', async () => {
      withBoth({}, { enabled: false });
      AiTeamAgentsAPI.update.mockResolvedValue({
        data: merged({ enabled: true }),
      });
      const wrapper = await mountPage();
      await card(wrapper, 'curator')
        .get('[data-testid="ai-team-part-auditor"] [role="switch"]')
        .trigger('click');
      await flushPromises();
      expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('auditor', {
        enabled: true,
      });
      expect(
        card(wrapper, 'curator')
          .get('[data-testid="ai-team-part-auditor"] [role="switch"]')
          .attributes('aria-checked')
      ).toBe('true');
    });

    it('opens the old "Configurar auditoria" address in its dialog', async () => {
      withBoth({}, { enabled: false });
      route.query = { configurar: 'auditor' };
      const wrapper = await mountPage();
      expect(mocks.dialog).toEqual(['open']);
      const dialog = wrapper.get('[data-testid="dialog"]');
      expect(dialog.text()).toContain('Curador, Auditor e Treinador');
      expect(shows(wrapper, 'ai-team-learn')).toBe(true);
      expect(shows(wrapper, 'ai-team-evaluate')).toBe(true);
      expect(dialog.text()).toContain('Instruções para aprender');
      expect(dialog.text()).toContain('Instruções para avaliar');
      expect(
        dialog.get('[data-testid="ai-team-evaluate-off"]').text()
      ).toContain('Avaliar está desligado');
      expect(CrmAiAuditAPI.show).toHaveBeenCalled();
    });

    it('saves each part on its own agent', async () => {
      withBoth({}, { custom_instructions: 'Antes' });
      route.query = { configurar: 'curator' };
      AiTeamAgentsAPI.update.mockImplementation(kind =>
        Promise.resolve({
          data: kind === 'auditor' ? merged() : curator({ instructions: true }),
        })
      );
      const wrapper = await mountPage();
      const dialog = wrapper.get('[data-testid="dialog"]');
      await dialog
        .get('[data-testid="ai-team-curator-daily-limit"]')
        .setValue(20);
      await dialog
        .get('#ai-team-instructions-curator')
        .setValue('Aprenda os preços');
      await dialog
        .get('#ai-team-instructions-auditor')
        .setValue('  Cite o protocolo  ');
      await saveAll(wrapper);
      expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('curator', {
        custom_instructions: 'Aprenda os preços',
        learning_daily_limit: 20,
      });
      expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('auditor', {
        custom_instructions: 'Cite o protocolo',
      });
      expect(mocks.dialog).toEqual(['open', 'close']);
    });

    it('saves only the Avaliar instructions when only they change', async () => {
      withBoth();
      route.query = { configurar: 'curator' };
      AiTeamAgentsAPI.update.mockResolvedValue({ data: merged() });
      const wrapper = await mountPage();
      expect(saveAllButton(wrapper).attributes('disabled')).toBeDefined();
      await wrapper
        .get('#ai-team-instructions-auditor')
        .setValue('Cite o protocolo');
      await saveAll(wrapper);
      expect(AiTeamAgentsAPI.update).toHaveBeenCalledTimes(1);
      expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('auditor', {
        custom_instructions: 'Cite o protocolo',
      });
    });
  });
});
