import { enableAutoUnmount, flushPromises, mount } from '@vue/test-utils';
import { reactive, ref } from 'vue';
import { withFullI18n } from 'test-i18n';
import CrmAiAPI from 'dashboard/api/crmAi';
import CrmAiAuditAPI from 'dashboard/api/crmAiAudit';
import AiActivityPage from '../pages/AiActivityPage.vue';

// Real messages: also proves the block and tab names and help texts exist.
withFullI18n();
// The route is shared: an old page left mounted would react to it.
enableAutoUnmount(afterEach);

const mocks = vi.hoisted(() => ({ role: 'administrator' }));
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
      '<header><h1>{{ title }}</h1><p>{{ description }}</p><slot name="tabs" /></header>',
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
vi.mock('../components/AiAuditCriteria.vue', () => ({
  default: { template: '<section data-testid="criteria-stub" />' },
}));
vi.mock('../components/AiAuditSettings.vue', () => ({
  default: { template: '<section data-testid="settings-stub" />' },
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

// Two rows: the blocks (Uso, Auditoria) and the tabs of the open block.
const rows = wrapper => wrapper.findAll('[role="tablist"]');
const blockButtons = wrapper => rows(wrapper)[0].findAll('[role="tab"]');
const tabButtons = wrapper => rows(wrapper)[1].findAll('[role="tab"]');
const selected = buttons => buttons.map(tab => tab.attributes('aria-selected'));
const shows = (wrapper, name) =>
  wrapper.find(`[data-testid="${name}"]`).exists();
const help = wrapper => wrapper.get('[data-testid="activity-tab-help"]').text();

describe('AI usage and audit page', () => {
  beforeEach(() => {
    mocks.role = 'administrator';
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

  it('shows the two blocks and opens the runs by default', async () => {
    const wrapper = await mountPage();

    expect(wrapper.get('h1').text()).toBe('AI usage and audit');
    expect(blockButtons(wrapper).map(button => button.text())).toEqual([
      'Usage',
      'Audit',
    ]);
    expect(selected(blockButtons(wrapper))).toEqual(['true', 'false']);
    expect(tabButtons(wrapper).map(button => button.text())).toEqual([
      'Runs',
      'Background',
      'Costs and usage',
    ]);
    expect(selected(tabButtons(wrapper))).toEqual(['true', 'false', 'false']);
    // A link to this same page skips the route guard: the page fills ?aba=.
    expect(router.replace).toHaveBeenCalledWith({
      query: { aba: 'execucoes' },
    });
    expect(shows(wrapper, 'runs-stub')).toBe(true);
    expect(shows(wrapper, 'costs-stub')).toBe(false);
    expect(help(wrapper)).toContain('why it failed');
    // The audit settings load only when the Auditoria block opens.
    expect(CrmAiAuditAPI.show).not.toHaveBeenCalled();
    expect(shows(wrapper, 'audit-off-notice')).toBe(false);
  });

  it('opens the costs from the address', async () => {
    route.query = { aba: 'custos' };
    const wrapper = await mountPage();

    expect(selected(tabButtons(wrapper))).toEqual(['false', 'false', 'true']);
    expect(router.replace).not.toHaveBeenCalled();
    expect(shows(wrapper, 'costs-stub')).toBe(true);
    expect(shows(wrapper, 'runs-stub')).toBe(false);
    expect(help(wrapper)).toContain('monthly limit');
  });

  it('opens the background work from the address', async () => {
    route.query = { aba: 'segundo-plano' };
    const wrapper = await mountPage();

    expect(selected(tabButtons(wrapper))).toEqual(['false', 'true', 'false']);
    expect(shows(wrapper, 'background-stub')).toBe(true);
    expect(shows(wrapper, 'runs-stub')).toBe(false);
    expect(shows(wrapper, 'costs-stub')).toBe(false);
    expect(help(wrapper)).toContain('daily reading of conversations');
  });

  it('opens the daily report of the audit, and says that it is off', async () => {
    route.query = { aba: 'relatorio' };
    const wrapper = await mountPage();

    expect(selected(blockButtons(wrapper))).toEqual(['false', 'true']);
    expect(tabButtons(wrapper).map(button => button.text())).toEqual([
      'Daily report',
      'Criteria',
      'Evolution',
      'History',
    ]);
    expect(selected(tabButtons(wrapper))).toEqual([
      'true',
      'false',
      'false',
      'false',
    ]);
    expect(shows(wrapper, 'audit-tab-relatorio')).toBe(true);
    expect(shows(wrapper, 'report-stub')).toBe(true);
    expect(shows(wrapper, 'runs-stub')).toBe(false);
    expect(CrmAiAuditAPI.show).toHaveBeenCalledTimes(1);
    expect(shows(wrapper, 'audit-off-notice')).toBe(true);

    // The notice opens the criteria.
    await wrapper
      .get('[data-testid="audit-off-notice"] button')
      .trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { aba: 'criterios', dia: undefined },
    });
  });

  it('shows the criteria and the settings, without the notice', async () => {
    route.query = { aba: 'criterios' };
    const wrapper = await mountPage();

    expect(selected(tabButtons(wrapper))).toEqual([
      'false',
      'true',
      'false',
      'false',
    ]);
    expect(shows(wrapper, 'criteria-stub')).toBe(true);
    expect(shows(wrapper, 'settings-stub')).toBe(true);
    expect(shows(wrapper, 'audit-off-notice')).toBe(false);
  });

  it('offers to try again when the audit settings fail', async () => {
    CrmAiAuditAPI.show.mockRejectedValueOnce(new Error('offline'));
    route.query = { aba: 'criterios' };
    const wrapper = await mountPage();

    expect(wrapper.find('[role="alert"]').exists()).toBe(true);
    expect(shows(wrapper, 'criteria-stub')).toBe(false);
  });

  it('opens a block on its first tab, and drops the day of the report', async () => {
    route.query = { aba: 'evolucao', dia: '2026-12-19' };
    const wrapper = await mountPage();
    expect(shows(wrapper, 'evolution-stub')).toBe(true);

    await blockButtons(wrapper)[0].trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      query: { aba: 'execucoes', dia: undefined },
    });

    router.push.mockClear();
    await blockButtons(wrapper)[1].trigger('click');
    expect(router.push).not.toHaveBeenCalled();
  });

  it('keeps the chosen tab and the run filters in the address', async () => {
    route.query = { aba: 'execucoes', failures: '1' };
    const wrapper = await mountPage();

    await tabButtons(wrapper)[2].trigger('click');
    // A new history step: Back returns to the other tab.
    expect(router.push).toHaveBeenCalledWith({
      query: { aba: 'custos', failures: '1' },
    });
    expect(router.replace).not.toHaveBeenCalled();

    route.query = { aba: 'custos', failures: '1' };
    await flushPromises();
    expect(shows(wrapper, 'costs-stub')).toBe(true);

    router.push.mockClear();
    await tabButtons(wrapper)[2].trigger('click');
    expect(router.push).not.toHaveBeenCalled();
  });

  it('shows the Histórico that came from Atendimento, with its Tipo filter', async () => {
    route.query = { aba: 'historico', type: 'case', conversation: '42' };
    const wrapper = await mountPage();

    expect(selected(blockButtons(wrapper))).toEqual(['false', 'true']);
    expect(selected(tabButtons(wrapper))).toEqual([
      'false',
      'false',
      'false',
      'true',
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
      query: {
        aba: 'relatorio',
        dia: undefined,
        type: undefined,
        conversation: undefined,
      },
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

  it.each(['execucoes', 'custos', 'relatorio', 'criterios', 'historico'])(
    'shows an attendant only their own summary, also on ?aba=%s',
    async aba => {
      mocks.role = 'agent';
      route.query = { aba };
      const wrapper = await mountPage();

      expect(wrapper.get('h1').text()).toBe('My audit summary');
      expect(rows(wrapper)).toHaveLength(0);
      expect(shows(wrapper, 'my-summary-stub')).toBe(true);
      expect(shows(wrapper, 'runs-stub')).toBe(false);
      expect(shows(wrapper, 'costs-stub')).toBe(false);
      expect(shows(wrapper, 'criteria-stub')).toBe(false);
      expect(shows(wrapper, 'history-stub')).toBe(false);
      expect(CrmAiAuditAPI.show).not.toHaveBeenCalled();
      expect(router.replace).not.toHaveBeenCalled();
    }
  );
});
