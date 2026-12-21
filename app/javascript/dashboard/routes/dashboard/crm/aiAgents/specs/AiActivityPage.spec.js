import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { reactive, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import AiActivityPage from '../pages/AiActivityPage.vue';

// Real messages: also proves the tab names and help texts exist.
withFullI18n();
// The route is shared: an old page left mounted would react to it.
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ role: 'administrator', dialog: [] }));
const route = reactive({ name: 'crm_ai_activity', query: {} });
const router = { replace: vi.fn(), push: vi.fn() };

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => route,
  useRouter: () => router,
}));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: name => ref(name === 'getCurrentRole' ? mocks.role : []),
}));
vi.mock('dashboard/api/crmAi', () => ({ default: { getSettings: vi.fn() } }));
vi.mock('dashboard/api/crmAiAudit', () => ({ default: { show: vi.fn() } }));
vi.mock('../../../settings/components/BaseSettingsHeader.vue', () => ({
  default: {
    props: ['title', 'description'],
    template:
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="tabs" /><slot name="actions" /></header>',
  },
}));
vi.mock('../components/AiRunsList.vue', () => ({
  default: { template: '<section data-testid="runs-stub" />' },
}));
vi.mock('../components/AiBackgroundRunsList.vue', () => ({
  default: { template: '<section data-testid="background-stub" />' },
}));
vi.mock('../../../settings/crmAi/Index.vue', () => ({
  default: { template: '<section data-testid="costs-stub" />' },
}));
vi.mock('../components/AiAuditReport.vue', () => ({
  default: { template: '<section data-testid="report-stub" />' },
}));
vi.mock('../components/AiAuditEvolution.vue', () => ({
  default: { template: '<section data-testid="evolution-stub" />' },
}));
vi.mock('../components/AiAuditConversations.vue', () => ({
  default: {
    emits: ['configure'],
    template:
      '<section data-testid="conversations-stub"><button data-testid="conversations-configure" @click="$emit(\'configure\')" /></section>',
  },
}));
// The real dialog uses <dialog>.showModal(): the stub says when it opens.
vi.mock('../components/AiAuditSetupDialog.vue', () => ({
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
      '<section data-testid="setup-dialog-stub" :data-ready="String(Boolean(setup))" :data-error="String(error)"><button data-testid="setup-close" @click="$emit(\'close\')" /><button data-testid="setup-retry" @click="$emit(\'retry\')" /></section>',
  },
}));
vi.mock('../../attendance/AttendanceHistory.vue', () => ({
  default: {
    props: { type: String, conversationId: String, isAdmin: Boolean },
    template:
      '<section data-testid="history-stub" :data-type="type" :data-conversation="conversationId" :data-admin="isAdmin" />',
  },
}));
vi.mock('../components/AiAuditMySummary.vue', () => ({
  default: { template: '<section data-testid="my-summary-stub" />' },
}));

const mountPage = async () => {
  const wrapper = mount(AiActivityPage, {
    global: { stubs: { RouterLink: true, Icon: true } },
  });
  await flushPromises();
  return wrapper;
};

// One row of tabs; Execuções has a second one (Mensagens / Em segundo plano).
const rows = wrapper => wrapper.findAll('[role="tablist"]');
const tabButtons = wrapper => rows(wrapper)[0].findAll('[role="tab"]');
const viewButtons = wrapper => rows(wrapper)[1].findAll('[role="tab"]');
const selected = buttons => buttons.map(tab => tab.attributes('aria-selected'));
const shows = (wrapper, name) =>
  wrapper.find(`[data-testid="${name}"]`).exists();
const help = wrapper => wrapper.get('[data-testid="activity-tab-help"]').text();
const CLEARED = {
  dia: undefined,
  type: undefined,
  conversation: undefined,
  de: undefined,
  ate: undefined,
  situacao: undefined,
  pagina: undefined,
  ver: undefined,
  tipo: undefined,
  periodo: undefined,
  failures: undefined,
  agent: undefined,
  days: undefined,
};

describe('AI usage and audit page', () => {
  beforeEach(() => {
    mocks.role = 'administrator';
    mocks.dialog = [];
    route.name = 'crm_ai_activity';
    route.query = {};
    router.replace.mockClear();
    router.push.mockClear();
    CrmAiAPI.getSettings.mockResolvedValue({
      data: {
        settings: { enabled: true },
        provider_status: { configured: true },
      },
    });
    CrmAiAuditAPI.show.mockReset();
    CrmAiAuditAPI.show.mockResolvedValue({
      data: { setting: { enabled: false }, criteria: [] },
    });
  });

  it('shows one row of tabs and opens the daily summary by default', async () => {
    const wrapper = await mountPage();

    expect(wrapper.get('h1').text()).toBe('AI usage and audit');
    expect(rows(wrapper)).toHaveLength(1);
    expect(tabButtons(wrapper).map(button => button.text())).toEqual([
      'Daily summary',
      'Conversations',
      'Runs',
      'History',
      'Costs',
    ]);
    expect(selected(tabButtons(wrapper))).toEqual([
      'true',
      'false',
      'false',
      'false',
      'false',
    ]);
    // A link to this same page skips the route guard: the page fills ?aba=.
    expect(router.replace).toHaveBeenCalledWith({ query: { aba: 'resumo' } });
    // The report of the day and the evolution, together.
    expect(shows(wrapper, 'report-stub')).toBe(true);
    expect(shows(wrapper, 'evolution-stub')).toBe(true);
    expect(shows(wrapper, 'runs-stub')).toBe(false);
    expect(help(wrapper)).toContain('how the scores evolve');
    expect(CrmAiAuditAPI.show).toHaveBeenCalledTimes(1);
    expect(shows(wrapper, 'audit-off-notice')).toBe(true);
  });

  it('opens the audit setup in a dialog, from the button and the address', async () => {
    route.query = { aba: 'resumo' };
    const wrapper = await mountPage();
    expect(mocks.dialog).toEqual(['close']);

    await wrapper.get('[data-testid="audit-configure"]').trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { aba: 'resumo', configurar: '1' },
    });
    // The off notice opens it too.
    router.push.mockClear();
    await wrapper
      .get('[data-testid="audit-off-notice"] button')
      .trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { aba: 'resumo', configurar: '1' },
    });

    route.query = { aba: 'resumo', configurar: '1' };
    await flushPromises();
    expect(mocks.dialog.at(-1)).toBe('open');
    const dialog = wrapper.get('[data-testid="setup-dialog-stub"]');
    expect(dialog.attributes('data-ready')).toBe('true');

    // Closing it takes ?configurar= off the address.
    await wrapper.get('[data-testid="setup-close"]').trigger('click');
    expect(router.replace).toHaveBeenLastCalledWith({
      query: { aba: 'resumo', configurar: undefined },
    });
  });

  it('loads the setup for the dialog on any tab, and retries', async () => {
    CrmAiAuditAPI.show.mockRejectedValueOnce(new Error('offline'));
    route.query = { aba: 'custos', configurar: '1' };
    const wrapper = await mountPage();

    expect(CrmAiAuditAPI.show).toHaveBeenCalledTimes(1);
    expect(mocks.dialog).toEqual(['open']);
    const dialog = wrapper.get('[data-testid="setup-dialog-stub"]');
    expect(dialog.attributes('data-error')).toBe('true');
    // The off notice is for the audit tabs only.
    expect(shows(wrapper, 'audit-off-notice')).toBe(false);

    await wrapper.get('[data-testid="setup-retry"]').trigger('click');
    await flushPromises();
    expect(CrmAiAuditAPI.show).toHaveBeenCalledTimes(2);
    expect(
      wrapper.get('[data-testid="setup-dialog-stub"]').attributes('data-ready')
    ).toBe('true');
  });

  it('does not load the audit setup on the runs or the costs', async () => {
    route.query = { aba: 'custos' };
    const wrapper = await mountPage();

    expect(selected(tabButtons(wrapper))).toEqual([
      'false',
      'false',
      'false',
      'false',
      'true',
    ]);
    expect(router.replace).not.toHaveBeenCalled();
    expect(shows(wrapper, 'costs-stub')).toBe(true);
    expect(help(wrapper)).toContain('monthly limit');
    expect(CrmAiAuditAPI.show).not.toHaveBeenCalled();
  });

  it('lists the conversations of the audit, and their dialog link opens the setup', async () => {
    route.query = { aba: 'conversas' };
    const wrapper = await mountPage();

    expect(shows(wrapper, 'conversations-stub')).toBe(true);
    expect(help(wrapper)).toContain('audited again');
    expect(shows(wrapper, 'audit-off-notice')).toBe(true);
    await wrapper
      .get('[data-testid="conversations-configure"]')
      .trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { aba: 'conversas', configurar: '1' },
    });
  });

  it('shows the runs of messages or the background work, by the Show filter', async () => {
    route.query = { aba: 'execucoes', failures: '1' };
    const wrapper = await mountPage();

    expect(viewButtons(wrapper).map(button => button.text())).toEqual([
      'Messages',
      'Background',
    ]);
    expect(selected(viewButtons(wrapper))).toEqual(['true', 'false']);
    expect(shows(wrapper, 'runs-stub')).toBe(true);
    expect(shows(wrapper, 'background-stub')).toBe(false);
    expect(help(wrapper)).toContain('why it failed');

    // The filters of one view do not go to the other.
    await viewButtons(wrapper)[1].trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { ...CLEARED, aba: 'execucoes', ver: 'segundo-plano' },
    });

    route.query = { aba: 'execucoes', ver: 'segundo-plano', tipo: 'x' };
    await flushPromises();
    expect(selected(viewButtons(wrapper))).toEqual(['false', 'true']);
    expect(shows(wrapper, 'background-stub')).toBe(true);
    expect(shows(wrapper, 'runs-stub')).toBe(false);
    expect(help(wrapper)).toContain('daily reading of conversations');

    router.push.mockClear();
    await viewButtons(wrapper)[0].trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { ...CLEARED, aba: 'execucoes', ver: undefined },
    });
  });

  it.each([
    [
      { aba: 'segundo-plano', tipo: 'daily_audit' },
      { aba: 'execucoes', ver: 'segundo-plano', tipo: 'daily_audit' },
    ],
    [
      { aba: 'relatorio', dia: '2026-12-19' },
      { aba: 'resumo', dia: '2026-12-19' },
    ],
    [{ aba: 'evolucao' }, { aba: 'resumo' }],
    [{ aba: 'criterios' }, { aba: 'resumo', configurar: '1' }],
    [{ aba: 'nada' }, { aba: 'resumo' }],
  ])('turns the old tab %o into %o', async (query, fixed) => {
    route.query = query;
    await mountPage();
    expect(router.replace).toHaveBeenCalledWith({ query: fixed });
  });

  it('keeps the chosen tab in the address, without the filters of the other', async () => {
    route.query = { aba: 'execucoes', failures: '1' };
    const wrapper = await mountPage();

    await tabButtons(wrapper)[4].trigger('click');
    // A new history step: Back returns to the other tab.
    expect(router.push).toHaveBeenCalledWith({
      query: { ...CLEARED, aba: 'custos', configurar: undefined },
    });
    expect(router.replace).not.toHaveBeenCalled();

    route.query = { aba: 'custos' };
    await flushPromises();
    expect(shows(wrapper, 'costs-stub')).toBe(true);

    router.push.mockClear();
    await tabButtons(wrapper)[4].trigger('click');
    expect(router.push).not.toHaveBeenCalled();
  });

  it('shows the Histórico that came from Atendimento, with its Tipo filter', async () => {
    route.query = { aba: 'historico', type: 'case', conversation: '42' };
    const wrapper = await mountPage();

    expect(selected(tabButtons(wrapper))).toEqual([
      'false',
      'false',
      'false',
      'true',
      'false',
    ]);
    const list = wrapper.get('[data-testid="history-stub"]');
    expect(list.attributes('data-type')).toBe('case');
    expect(list.attributes('data-conversation')).toBe('42');
    expect(list.attributes('data-admin')).toBe('true');
    expect(help(wrapper)).toContain('passed to the team');
    // The daily audit being off says nothing about this list.
    expect(shows(wrapper, 'audit-off-notice')).toBe(false);
    const filter = wrapper.get('[data-testid="history-type-filter"]');
    expect(
      filter.findAll('option').map(option => option.element.value)
    ).toEqual(['all', 'handoff', 'case', 'budget']);
    expect(filter.element.value).toBe('case');

    await filter.setValue('all');
    expect(router.replace).toHaveBeenLastCalledWith({
      query: { aba: 'historico', conversation: '42' },
    });
    await wrapper
      .get('[data-testid="history-conversation-filter"]')
      .trigger('click');
    expect(router.replace).toHaveBeenLastCalledWith({
      query: { aba: 'historico', type: 'case' },
    });

    // Another tab drops the filters of the Histórico.
    await tabButtons(wrapper)[0].trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { ...CLEARED, aba: 'resumo', configurar: undefined },
    });
  });

  it('opens the Histórico on every type for an unknown one', async () => {
    route.query = { aba: 'historico', type: 'nada' };
    const wrapper = await mountPage();

    expect(
      wrapper.get('[data-testid="history-stub"]').attributes('data-type')
    ).toBe('all');
    expect(shows(wrapper, 'history-conversation-filter')).toBe(false);
  });

  it('leaves the address alone while going to another page', async () => {
    route.query = { aba: 'custos' };
    await mountPage();

    route.name = 'crm_ai_knowledge';
    route.query = {};
    await flushPromises();
    expect(router.replace).not.toHaveBeenCalled();
    expect(router.push).not.toHaveBeenCalled();
  });

  it.each(['resumo', 'conversas', 'execucoes', 'custos', 'historico'])(
    'shows an attendant only their own summary, also on ?aba=%s',
    async aba => {
      mocks.role = 'agent';
      route.query = { aba, configurar: '1' };
      const wrapper = await mountPage();

      expect(wrapper.get('h1').text()).toBe('My audit summary');
      expect(rows(wrapper)).toHaveLength(0);
      expect(shows(wrapper, 'my-summary-stub')).toBe(true);
      expect(shows(wrapper, 'runs-stub')).toBe(false);
      expect(shows(wrapper, 'costs-stub')).toBe(false);
      expect(shows(wrapper, 'conversations-stub')).toBe(false);
      expect(shows(wrapper, 'setup-dialog-stub')).toBe(false);
      expect(shows(wrapper, 'audit-configure')).toBe(false);
      expect(shows(wrapper, 'history-stub')).toBe(false);
      expect(CrmAiAuditAPI.show).not.toHaveBeenCalled();
      expect(router.replace).not.toHaveBeenCalled();
    }
  );
});
