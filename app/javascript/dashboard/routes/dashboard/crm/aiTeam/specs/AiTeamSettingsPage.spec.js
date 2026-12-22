import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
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
vi.mock('dashboard/api/crmAiAudit', () => ({ default: { show: vi.fn() } }));
// The real dialog uses <dialog>.showModal(): the stub says when it opens.
vi.mock('../../aiAgents/components/AiAuditSetupDialog.vue', () => ({
  default: {
    props: { setup: Object, error: Boolean },
    emits: ['close', 'retry', 'changed', 'saved'],
    methods: {
      open() {
        mocks.dialog.push('open');
      },
      close() {
        mocks.dialog.push('close');
      },
    },
    template:
      '<section data-testid="setup-dialog-stub" :data-ready="String(Boolean(setup))"><button data-testid="setup-close" @click="$emit(\'close\')" /><button data-testid="setup-saved" @click="$emit(\'saved\', { setting: { enabled: true } })" /></section>',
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

const agent = (kind, extra = {}) => ({
  kind,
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
  const wrapper = mount(AiTeamSettingsPage);
  await flushPromises();
  return wrapper;
};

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

  it('lists the agents in order, the next ones as coming soon', async () => {
    const wrapper = await mountPage();
    const cards = wrapper.findAll('[data-testid^="ai-team-agent-"]');
    expect(cards.map(item => item.attributes('data-testid'))).toEqual([
      'ai-team-agent-analyst',
      'ai-team-agent-prospector',
      'ai-team-agent-supervisor',
    ]);
    expect(cards[0].text()).toContain('Só leitura');
    expect(cards[0].text()).toContain('funções com Relatórios');
    expect(cards[1].text()).toContain('Em breve');
    expect(cards[1].find('[role="switch"]').exists()).toBe(false);
    // Suggest-only: no autonomy to choose, a person makes the changes.
    expect(cards[2].text()).toContain('Só sugere');
    expect(cards[2].text()).not.toContain('Só leitura');
    expect(cards[2].find('fieldset').exists()).toBe(false);
  });

  it('switches an agent off at once', async () => {
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: agent('analyst', { available: true, acts: false, enabled: false }),
    });
    const wrapper = await mountPage();
    await wrapper
      .find('[data-testid="ai-team-agent-analyst"] [role="switch"]')
      .trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('analyst', {
      enabled: false,
    });
  });

  it('shows the Auditor last, with the audit switch and its criteria button', async () => {
    withAgents([...AGENTS(), auditor()]);
    const wrapper = await mountPage();
    const cards = wrapper.findAll('[data-testid^="ai-team-agent-"]');
    expect(cards.at(-1).attributes('data-testid')).toBe(
      'ai-team-agent-auditor'
    );
    const box = card(wrapper, 'auditor');
    expect(box.text()).toContain('Auditor');
    expect(box.text()).toContain('liga ou desliga a auditoria diária');
    // Not asked in the Central: no "Quem pode pedir", no autonomy.
    expect(box.text()).not.toContain('Quem pode pedir');
    expect(box.find('fieldset').exists()).toBe(false);
    expect(box.get('[role="switch"]').attributes('aria-checked')).toBe('false');

    await box.get('[data-testid="ai-team-auditor-setup"]').trigger('click');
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

  it('opens the criteria and schedule from the address and reads the Auditor again on close', async () => {
    withAgents([auditor()]);
    route.query = { configurar: 'auditor' };
    const wrapper = await mountPage();
    expect(CrmAiAuditAPI.show).toHaveBeenCalledTimes(1);
    expect(mocks.dialog).toEqual(['open']);
    expect(
      wrapper.get('[data-testid="setup-dialog-stub"]').attributes('data-ready')
    ).toBe('true');

    // The switch inside the dialog is the same: the card follows it.
    withAgents([auditor({ enabled: true })]);
    await wrapper.get('[data-testid="setup-saved"]').trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.get).toHaveBeenCalledTimes(2);
    expect(
      card(wrapper, 'auditor').get('[role="switch"]').attributes('aria-checked')
    ).toBe('true');

    await wrapper.get('[data-testid="setup-close"]').trigger('click');
    await flushPromises();
    expect(router.replace).toHaveBeenCalledWith({
      query: { configurar: undefined },
    });
    expect(AiTeamAgentsAPI.get).toHaveBeenCalledTimes(3);
  });

  it('lets only administrators change the Auditor', async () => {
    withAgents([auditor({ allowed: false })]);
    route.query = { configurar: 'auditor' };
    const wrapper = await mountPage();
    const box = card(wrapper, 'auditor');
    expect(box.get('[role="switch"]').attributes('disabled')).toBeDefined();
    expect(shows(wrapper, 'ai-team-auditor-setup')).toBe(false);
    expect(box.get('textarea').attributes('disabled')).toBeDefined();
    expect(mocks.dialog).toEqual([]);
    expect(CrmAiAuditAPI.show).not.toHaveBeenCalled();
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
    const box = card(wrapper, 'analyst');
    expect(box.text()).toContain('Instruções personalizadas');
    expect(box.text()).toContain('Lista de bloqueio');
    expect(shows(wrapper, 'ai-team-instructions-save')).toBe(false);
    expect(shows(wrapper, 'ai-team-instructions-reset')).toBe(false);

    await box.get('textarea').setValue('  [TESTE] Responda em tópicos.  ');
    expect(box.get('[data-testid="ai-team-instructions-count"]').text()).toBe(
      '28 de 2000 caracteres'
    );
    await box.get('[data-testid="ai-team-instructions-save"]').trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('analyst', {
      custom_instructions: '  [TESTE] Responda em tópicos.  ',
    });
    // Saved: the button goes away and "Voltar ao padrão" shows.
    expect(shows(wrapper, 'ai-team-instructions-save')).toBe(false);
    expect(shows(wrapper, 'ai-team-instructions-reset')).toBe(true);
  });

  it('goes back to the default with an empty text', async () => {
    withAgents([
      agent('qualifier', {
        available: true,
        instructions: true,
        custom_instructions: '[TESTE] Dê nota alta a clínicas.',
      }),
    ]);
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: agent('qualifier', { available: true, instructions: true }),
    });
    const wrapper = await mountPage();
    const box = card(wrapper, 'qualifier');
    expect(box.get('textarea').element.value).toBe(
      '[TESTE] Dê nota alta a clínicas.'
    );
    await box
      .get('[data-testid="ai-team-instructions-reset"]')
      .trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('qualifier', {
      custom_instructions: '',
    });
    expect(box.get('textarea').element.value).toBe('');
    expect(shows(wrapper, 'ai-team-instructions-reset')).toBe(false);
  });

  it('does not save a text over the limit', async () => {
    const wrapper = await mountPage();
    const box = card(wrapper, 'analyst');
    await box.get('textarea').setValue('a'.repeat(2001));
    expect(box.get('[data-testid="ai-team-instructions-count"]').text()).toBe(
      'Texto acima do limite de 2000 caracteres.'
    );
    expect(
      box
        .get('[data-testid="ai-team-instructions-save"]')
        .attributes('disabled')
    ).toBeDefined();
  });

  it('says the agents with fixed rules have no instructions', async () => {
    const wrapper = await mountPage();
    expect(
      card(wrapper, 'supervisor')
        .get('[data-testid="ai-team-instructions-fixed-supervisor"]')
        .text()
    ).toContain('regras fixas');
    expect(card(wrapper, 'supervisor').find('textarea').exists()).toBe(false);
  });
});
