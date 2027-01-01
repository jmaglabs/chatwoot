import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import { computed, reactive } from 'vue';
import { withFullI18n } from 'test-i18n';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import CrmCommentAgentAPI from 'dashboard/api/crmCommentAgent';
import AiTeamSettingsPage from '../pages/AiTeamSettingsPage.vue';

withFullI18n('pt_BR');
// The route is shared: an old page left mounted would react to it.
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ dialog: [], isAdmin: true, social: false }));
const route = reactive({ name: 'crm_ai_team_settings', query: {} });
const router = { replace: vi.fn(), push: vi.fn() };
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => route,
  useRouter: () => router,
}));
// The frame's link to Registro de atividades asks whether it may be opened.
vi.mock('dashboard/components-next/sidebar/provider', () => ({
  useRouteAccess: () => ({ isAllowed: () => false }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountScopedRoute: (name, params, query) => ({ name, query }),
  }),
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: computed(() => mocks.isAdmin) }),
}));
vi.mock('dashboard/composables/useSocialAccess', () => ({
  useSocialAccess: () => ({
    hasSocialInbox: computed(() => mocks.social),
  }),
}));
vi.mock('dashboard/api/crmCommentAgent', () => ({
  default: { show: vi.fn(), save: vi.fn() },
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
describe('AiTeamSettingsPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.dialog = [];
    mocks.isAdmin = true;
    mocks.social = false;
    route.query = {};
    withAgents(AGENTS());
    CrmCommentAgentAPI.show.mockResolvedValue({
      data: { payload: { enabled: false, instructions: '' } },
    });
  });

  it('keeps the Relacionamento away from who has no comments', async () => {
    const wrapper = await mountPage();
    expect(shows(wrapper, 'comment-agent-card')).toBe(false);
    expect(CrmCommentAgentAPI.show).not.toHaveBeenCalled();
  });

  it('shows the Relacionamento on Atendimento, with its switch and page', async () => {
    mocks.social = true;
    CrmCommentAgentAPI.save.mockResolvedValue({
      data: { payload: { enabled: true, instructions: 'Seja alegre.' } },
    });
    const wrapper = await mountPage();
    const service = wrapper.get('[data-testid="ai-team-group-service"]');
    const relationship = () =>
      service.get('[data-testid="comment-agent-card"]');

    expect(relationship().get('h3').text()).toBe('Relacionamento');
    expect(relationship().text()).toContain('Responder todos com IA');
    expect(relationship().text()).toContain('Sem instruções personalizadas');
    expect(relationship().get('[role="switch"]').attributes()).toMatchObject({
      'aria-checked': 'false',
    });

    await relationship().get('[role="switch"]').trigger('click');
    await flushPromises();
    expect(CrmCommentAgentAPI.save).toHaveBeenCalledWith({ enabled: true });
    expect(relationship().get('[role="switch"]').attributes()).toMatchObject({
      'aria-checked': 'true',
    });
    expect(relationship().text()).toContain('Com instruções personalizadas');

    await relationship()
      .get('[data-testid="comment-agent-open"]')
      .trigger('click');
    expect(router.push).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'crm_ai_comment_agent' })
    );
    // The other agents are not touched.
    expect(AiTeamAgentsAPI.update).not.toHaveBeenCalled();
  });

  it('shows short cards by area: switch, summary and details button', async () => {
    const wrapper = await mountPage();
    // The header is the one of every tab; the text of Agentes is under it.    expect(wrapper.get('h1').text()).toBe('Equipe de IA');
    expect(wrapper.get('[data-testid="ai-team-intro"]').text()).toContain(
      'Ligue os agentes'
    );
    const cards = wrapper.findAll('[data-testid^="ai-team-agent-"]');
    expect(cards.map(item => item.attributes('data-testid'))).toEqual([
      'ai-team-agent-prospector',
      'ai-team-agent-supervisor',
      'ai-team-agent-analyst',
    ]);
    const [prospector, supervisor, analyst] = cards;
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

  it('groups the agents by area and leaves the empty areas out', async () => {
    const wrapper = await mountPage();
    expect(
      wrapper
        .findAll('[data-testid^="ai-team-group-"] h2')
        .map(title => title.text())
    ).toEqual(['Vendas', 'Atendimento', 'Dados']);

    wrapper.unmount();
    withAgents([qualifier()]);
    const only = await mountPage();
    expect(only.findAll('[data-testid^="ai-team-group-"]')).toHaveLength(1);
    expect(only.get('[data-testid="ai-team-group-sales"]').text()).toContain(
      'Qualificador'
    );
  });

  // What the Cérebro and Avaliações set up has no card here.
  const moved = () => [
    agent('curator', { available: true, acts: false }),
    agent('auditor', {
      available: true,
      acts: false,
      merged_into: 'curator',
    }),
    agent('trainer', {
      available: true,
      acts: false,
      merged_into: 'curator',
      own_switch: false,
    }),
  ];
  const links = wrapper =>
    wrapper
      .findAllComponents(RouterLinkStub)
      .map(link => link.props('to').name);

  it('says where the Curador, the Treinador and the Auditor are now', async () => {
    withAgents([...AGENTS(), ...moved()]);
    const wrapper = await mountPage();
    ['curator', 'auditor', 'trainer'].forEach(kind => {
      expect(shows(wrapper, `ai-team-agent-${kind}`)).toBe(false);
    });
    const note = wrapper.get('[data-testid="ai-team-moved"]').text();
    expect(note).toContain('configurados no Cérebro');
    expect(note).toContain('configuradas em Avaliações');
    expect(links(wrapper)).toEqual([
      'crm_ai_knowledge',
      'activity_log_ratings',
    ]);
    expect(router.replace).not.toHaveBeenCalled();
  });

  it('keeps Avaliações, of administrators, out of the note of the others', async () => {
    mocks.isAdmin = false;
    const wrapper = await mountPage();
    expect(links(wrapper)).toEqual(['crm_ai_knowledge']);
  });

  it.each([
    [{ configurar: 'curator' }, 'crm_ai_knowledge', { configurar: 'curator' }],
    [
      { configurar: 'curator', aba: 'analisar' },
      'crm_ai_knowledge',
      { configurar: 'curator', parte: 'analisar' },
    ],
    [
      { configurar: 'curator', aba: 'avaliar' },
      'activity_log_ratings',
      { configurar: 'auditor' },
    ],
    [
      { configurar: 'auditor' },
      'activity_log_ratings',
      { configurar: 'auditor' },
    ],
  ])('takes the old link %o to its new place', async (query, name, then) => {
    route.query = query;
    await mountPage();
    expect(router.replace).toHaveBeenCalledWith({ name, query: then });
  });

  it('lets only administrators switch the agents only they ask', async () => {
    mocks.isAdmin = false;
    AiTeamAgentsAPI.get.mockResolvedValue({
      data: {
        payload: [
          agent('coordinator', {
            available: true,
            enabled: false,
            permission: 'administrator',
          }),
          qualifier(),
        ],
      },
    });
    const wrapper = await mountPage();

    const locked = wrapper.get('[data-testid="ai-team-agent-coordinator"]');
    expect(locked.find('[role="switch"]').exists()).toBe(false);
    expect(
      locked.find('[data-testid="ai-team-open-coordinator"]').exists()
    ).toBe(false);
    expect(locked.text()).toContain('Só administradores');
    expect(
      wrapper
        .get('[data-testid="ai-team-agent-qualifier"]')
        .find('[role="switch"]')
        .exists()
    ).toBe(true);
  });

  it('takes nobody else to a page of administrators', async () => {
    mocks.isAdmin = false;
    route.query = { configurar: 'auditor' };
    await mountPage();
    expect(router.replace).not.toHaveBeenCalled();
  });
});
