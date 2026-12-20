import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import SupportCasesAPI from 'dashboard/api/supportCases';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAlertsPage from '../CrmAlertsPage.vue';
import CrmAlertsWatcher from '../CrmAlertsWatcher.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  dispatch: vi.fn(),
  replace: vi.fn(),
  route: null,
  isAdmin: null,
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', async () => {
  const { reactive } = await vi.importActual('vue');
  mocks.route = reactive({ query: {} });
  return {
    useRoute: () => mocks.route,
    useRouter: () => ({ push: mocks.push, replace: mocks.replace }),
  };
});
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
  useMapGetter: () => ref({ open: 1, acknowledged: 2 }),
}));
vi.mock('dashboard/composables/useAdmin', async () => {
  const { ref: vueRef } = await vi.importActual('vue');
  mocks.isAdmin = vueRef(false);
  return { useAdmin: () => ({ isAdmin: mocks.isAdmin }) };
});
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params) => ({ name, params }),
  }),
}));
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: {
    getHandoffs: vi.fn(),
    acknowledgeHandoff: vi.fn(),
    resolveHandoff: vi.fn(),
    getBudgetAlerts: vi.fn(),
    acknowledgeBudgetAlert: vi.fn(),
  },
}));

vi.mock('dashboard/api/supportCases', () => ({
  default: { list: vi.fn(), acknowledge: vi.fn() },
}));

vi.mock('../GiveBackGuidanceDialog.vue', () => ({
  default: {
    emits: ['done', 'failed'],
    data: () => ({ target: null }),
    methods: {
      open(target) {
        this.target = target;
      },
    },
    template:
      '<div v-if="target" data-testid="fake-guidance" :data-kind="target.kind" :data-id="target.id" :data-conversation="target.conversationId" :data-question="target.question" :data-summary="target.summary"><button data-testid="fake-guidance-done" @click="$emit(\'done\', target)" /></div>',
  },
}));

vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<main><h1>{{ title }}</h1><slot name="tabs" /><slot /></main>',
  },
}));
vi.mock('dashboard/components-next/tabbar/TabBar.vue', () => ({
  default: {
    props: ['tabs', 'initialActiveTab'],
    emits: ['tabChanged'],
    template:
      '<nav><button v-for="tab in tabs" :key="tab.key" :data-testid="\'tab-\' + tab.key" @click="$emit(\'tabChanged\', tab)">{{ tab.label }} {{ tab.count }}</button></nav>',
  },
}));

const alertRow = (overrides = {}) => ({
  id: 11,
  reason: 'customer_asked',
  status: 'open',
  summary: 'Quer falar com vendas',
  agent_name: 'Luna',
  conversation_id: 42,
  inbox_name: 'Site',
  contact_name: 'Maria',
  assignee_name: null,
  created_at: '2026-12-17T10:00:00Z',
  ...overrides,
});

const caseRow = (overrides = {}) => ({
  id: 7,
  title: 'Trocar o tamanho do pedido',
  status: 'open',
  conversation_id: 50,
  contact_name: 'Joana',
  inbox_name: 'WhatsApp',
  acknowledged_by_name: null,
  created_at: '2026-12-17T11:00:00Z',
  ...overrides,
});

const noCases = () =>
  SupportCasesAPI.list.mockResolvedValue({
    data: { payload: [], next_page: null },
  });

const mounted = [];

const mountPage = async () => {
  const wrapper = mount(CrmAlertsPage, {
    global: {
      stubs: {
        RouterLink: RouterLinkStub,
        Spinner: true,
      },
    },
  });
  mounted.push(wrapper);
  await flushPromises();
  return wrapper;
};

afterEach(() => {
  // Unmounting removes the bus listeners, so tests do not leak into others.
  mounted.splice(0).forEach(wrapper => wrapper.unmount());
});

describe('Central de alertas', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.route.query = {};
    mocks.replace.mockImplementation(({ query }) => {
      mocks.route.query = query;
    });
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [alertRow()] },
    });
    noCases();
  });

  it('lists handoffs and cases the AI opened together, newest first, each with its type', async () => {
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [caseRow()], next_page: null },
    });
    const wrapper = await mountPage();

    expect(SupportCasesAPI.list).toHaveBeenCalledWith({
      status: ['open'],
      page: 1,
    });
    const rows = wrapper.findAll('[data-testid="crm-alert-row"]');
    expect(rows.map(row => row.attributes('data-kind'))).toEqual([
      'case',
      'handoff',
    ]);
    expect(rows[0].get('[data-testid="crm-alert-type"]').text()).toBe(
      'CRM_ALERTS.TYPES.CASE'
    );
    expect(rows[0].get('[data-testid="crm-alert-summary"]').text()).toBe(
      'Trocar o tamanho do pedido'
    );
    expect(rows[0].get('[data-testid="crm-alert-status"]').text()).toBe(
      'CRM_ALERTS.CASE_NOT_TAKEN'
    );
    expect(rows[1].get('[data-testid="crm-alert-type"]').text()).toBe(
      'CRM_ALERTS.TYPES.HANDOFF'
    );
    expect(rows[0].find('[data-testid="crm-alert-give-back"]').exists()).toBe(
      false
    );
    const details = rows[0]
      .findAllComponents(RouterLinkStub)
      .map(link => link.props('to'));
    expect(details).toContainEqual({
      name: 'crm_alert_case',
      params: { caseId: 7 },
    });
  });

  it('shows resolved cases in the history next to the given back handoffs', async () => {
    const wrapper = await mountPage();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
    SupportCasesAPI.list.mockResolvedValue({
      data: {
        payload: [
          caseRow({ status: 'resolved', resolved_at: '2026-12-17T12:00:00Z' }),
        ],
        next_page: null,
      },
    });

    await wrapper.get('[data-testid="tab-released"]').trigger('click');
    await flushPromises();

    expect(SupportCasesAPI.list).toHaveBeenLastCalledWith({
      status: ['resolved'],
      page: 1,
    });
    expect(wrapper.get('[data-testid="crm-alert-status"]').text()).toBe(
      'CRM_ALERTS.CASE_RESOLVED'
    );
    expect(wrapper.find('[data-testid="crm-alert-take-case"]').exists()).toBe(
      false
    );
  });

  it('filters by type through the address', async () => {
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [caseRow()], next_page: null },
    });
    const wrapper = await mountPage();
    expect(wrapper.findAll('[data-testid="crm-alert-row"]')).toHaveLength(2);
    const picker = wrapper.get('[data-testid="crm-alert-type-filter"]');
    expect(picker.element.value).toBe('all');
    expect(
      picker.findAll('option').map(option => option.element.value)
    ).toEqual(['all', 'handoff', 'case']);

    CrmAiAgentsAPI.getHandoffs.mockClear();
    await picker.setValue('case');
    await flushPromises();

    expect(mocks.replace).toHaveBeenCalledWith({ query: { type: 'case' } });
    expect(CrmAiAgentsAPI.getHandoffs).not.toHaveBeenCalled();
    const rows = wrapper.findAll('[data-testid="crm-alert-row"]');
    expect(rows).toHaveLength(1);
    expect(rows[0].attributes('data-kind')).toBe('case');

    await picker.setValue('handoff');
    await flushPromises();
    expect(
      wrapper
        .findAll('[data-testid="crm-alert-row"]')
        .map(row => row.attributes('data-kind'))
    ).toEqual(['handoff']);

    await picker.setValue('all');
    await flushPromises();
    expect(mocks.replace).toHaveBeenLastCalledWith({ query: {} });
    expect(wrapper.findAll('[data-testid="crm-alert-row"]')).toHaveLength(2);
  });

  it('opens on the cases of one conversation from the old cases address', async () => {
    mocks.route.query = { type: 'case', conversation: '50' };
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [caseRow()], next_page: null },
    });
    const wrapper = await mountPage();

    expect(SupportCasesAPI.list).toHaveBeenCalledWith({
      status: ['open'],
      page: 1,
      conversation_id: '50',
    });
    expect(CrmAiAgentsAPI.getHandoffs).not.toHaveBeenCalled();
    const chip = wrapper.get('[data-testid="crm-alert-conversation-filter"]');
    expect(chip.text()).toBe('CRM_ALERTS.FILTER.CONVERSATION');

    await chip.trigger('click');
    await flushPromises();
    expect(mocks.replace).toHaveBeenLastCalledWith({ query: { type: 'case' } });
    expect(
      wrapper.find('[data-testid="crm-alert-conversation-filter"]').exists()
    ).toBe(false);
  });

  it('keeps only the handoffs of the conversation in the filter', async () => {
    mocks.route.query = { conversation: '43' };
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: {
        payload: [alertRow(), alertRow({ id: 12, conversation_id: 43 })],
      },
    });
    const wrapper = await mountPage();

    const rows = wrapper.findAll('[data-testid="crm-alert-row"]');
    expect(rows).toHaveLength(1);
    expect(rows[0].text()).toContain('#43');
  });

  it('takes a case and opens it to be resolved', async () => {
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [caseRow()], next_page: null },
    });
    SupportCasesAPI.acknowledge.mockResolvedValue({});
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="crm-alert-take-case"]').trigger('click');
    await flushPromises();

    expect(SupportCasesAPI.acknowledge).toHaveBeenCalledWith(7);
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.CASE_TAKEN');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'crm_alert_case',
      params: { caseId: 7 },
    });
    expect(
      wrapper
        .findAll('[data-testid="crm-alert-row"]')
        .map(row => row.attributes('data-kind'))
    ).toEqual(['handoff']);
  });

  it('offers the guidance on a case someone is attending, and opens it from the title', async () => {
    const wrapper = await mountPage();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
    SupportCasesAPI.list.mockResolvedValue({
      data: {
        payload: [
          caseRow({
            status: 'acknowledged',
            acknowledged_by_name: 'Ana',
            acknowledged_at: '2026-12-17T11:30:00Z',
          }),
        ],
        next_page: null,
      },
    });

    await wrapper.get('[data-testid="tab-acknowledged"]').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-testid="crm-alert-status"]').text()).toBe(
      'CRM_ALERTS.CASE_TAKEN_BY'
    );
    expect(wrapper.find('[data-testid="crm-alert-take-case"]').exists()).toBe(
      false
    );
    expect(
      wrapper.find('[data-testid="crm-alert-case-details"]').exists()
    ).toBe(false);
    expect(wrapper.get('[data-testid="crm-alert-guide"]').exists()).toBe(true);
    expect(
      wrapper.get('[data-testid="crm-alert-actions"]').classes()
    ).toContain('grid-cols-1');
    expect(
      wrapper.getComponent('[data-testid="crm-alert-summary"]').props('to')
    ).toEqual({ name: 'crm_alert_case', params: { caseId: 7 } });
  });

  it('loads more cases when there is another page', async () => {
    SupportCasesAPI.list
      .mockResolvedValueOnce({ data: { payload: [caseRow()], next_page: 2 } })
      .mockResolvedValueOnce({
        data: { payload: [caseRow({ id: 8 })], next_page: null },
      });
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="crm-alert-more-cases"]').trigger('click');
    await flushPromises();

    expect(SupportCasesAPI.list).toHaveBeenLastCalledWith({
      status: ['open'],
      page: 2,
    });
    expect(wrapper.findAll('[data-kind="case"]')).toHaveLength(2);
    expect(wrapper.find('[data-testid="crm-alert-more-cases"]').exists()).toBe(
      false
    );
  });

  it('still lists handoffs when cases are off for the account', async () => {
    SupportCasesAPI.list.mockRejectedValue({ response: { status: 403 } });
    const wrapper = await mountPage();

    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(wrapper.findAll('[data-testid="crm-alert-row"]')).toHaveLength(1);
  });

  it('reloads when the AI opens or someone updates a case', async () => {
    const wrapper = await mountPage();
    SupportCasesAPI.list.mockResolvedValue({
      data: { payload: [caseRow()], next_page: null },
    });

    emitter.emit(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, { created: true });
    await flushPromises();

    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(wrapper.findAll('[data-testid="crm-alert-row"]')).toHaveLength(2);
  });

  it('lists new alerts with the conversation, reason and who has it', async () => {
    const wrapper = await mountPage();

    expect(CrmAiAgentsAPI.getHandoffs).toHaveBeenCalledWith({
      status: ['open'],
    });
    expect(wrapper.get('[data-testid="tab-open"]').text()).toContain('1');
    expect(wrapper.get('[data-testid="tab-acknowledged"]').text()).toContain(
      '2'
    );
    const row = wrapper.get('[data-testid="crm-alert-row"]');
    expect(row.text()).toContain('#42');
    expect(row.text()).toContain('Maria');
    expect(row.text()).toContain('CRM_AI_AGENTS.REASONS.CUSTOMER_ASKED');
    expect(row.text()).toContain('Luna');
    expect(row.get('[data-testid="crm-alert-summary"]').text()).toBe(
      'Quer falar com vendas'
    );
    expect(row.get('[data-testid="crm-alert-status"]').text()).toBe(
      'CRM_ALERTS.UNASSIGNED'
    );
    expect(row.getComponent(RouterLinkStub).props('to')).toEqual({
      name: 'inbox_conversation',
      params: { conversation_id: 42 },
    });
  });

  it('attends an alert and opens the conversation', async () => {
    CrmAiAgentsAPI.acknowledgeHandoff.mockResolvedValue({});
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="crm-alert-attend"]').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.acknowledgeHandoff).toHaveBeenCalledWith(11);
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.ATTENDED');
    expect(mocks.push).toHaveBeenCalledWith({
      name: 'inbox_conversation',
      params: { conversation_id: 42 },
    });
    expect(wrapper.find('[data-testid="crm-alert-row"]').exists()).toBe(false);
    expect(wrapper.find('[data-testid="crm-alerts-empty"]').exists()).toBe(
      true
    );
  });

  it('offers only "Assumir" and the guidance, side by side, never giving back without it', async () => {
    const wrapper = await mountPage();

    const actions = wrapper.get('[data-testid="crm-alert-actions"]');
    expect(actions.classes()).toEqual(
      expect.arrayContaining(['grid', 'grid-cols-2', 'w-full'])
    );
    expect(
      actions.findAll('button').map(button => button.attributes('data-testid'))
    ).toEqual(['crm-alert-attend', 'crm-alert-guide']);
    expect(actions.text()).toContain('CRM_AI_AGENTS.GUIDANCE.OPEN_SHORT');
    expect(wrapper.find('[data-testid="crm-alert-give-back"]').exists()).toBe(
      false
    );
    expect(CrmAiAgentsAPI.resolveHandoff).not.toHaveBeenCalled();
  });

  it('keeps the alert and warns when attending fails', async () => {
    CrmAiAgentsAPI.acknowledgeHandoff.mockRejectedValue(new Error('offline'));
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="crm-alert-attend"]').trigger('click');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.ERROR');
    expect(mocks.push).not.toHaveBeenCalled();
    expect(wrapper.findAll('[data-testid="crm-alert-row"]')).toHaveLength(1);
  });

  it('refreshes the list when the alert was given back meanwhile', async () => {
    CrmAiAgentsAPI.acknowledgeHandoff.mockRejectedValue({
      response: { data: { message: 'Esta conversa já foi devolvida à IA.' } },
    });
    const wrapper = await mountPage();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });

    await wrapper.get('[data-testid="crm-alert-attend"]').trigger('click');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith(
      'Esta conversa já foi devolvida à IA.'
    );
    expect(mocks.push).not.toHaveBeenCalled();
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(wrapper.find('[data-testid="crm-alert-row"]').exists()).toBe(false);
  });

  it('ignores a late answer of the tab left behind', async () => {
    const wrapper = await mountPage();
    let answerAcknowledged;
    CrmAiAgentsAPI.getHandoffs
      .mockReturnValueOnce(
        new Promise(resolve => {
          answerAcknowledged = resolve;
        })
      )
      .mockResolvedValueOnce({
        data: {
          payload: [
            alertRow({ id: 31, conversation_id: 77, status: 'released' }),
          ],
        },
      });

    await wrapper.get('[data-testid="tab-acknowledged"]').trigger('click');
    await wrapper.get('[data-testid="tab-released"]').trigger('click');
    await flushPromises();
    answerAcknowledged({
      data: {
        payload: [
          alertRow({ id: 21, conversation_id: 55, status: 'acknowledged' }),
        ],
      },
    });
    await flushPromises();

    const rows = wrapper.findAll('[data-testid="crm-alert-row"]');
    expect(rows).toHaveLength(1);
    expect(rows[0].text()).toContain('#77');
    expect(wrapper.find('[data-testid="crm-alert-give-back"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
  });

  it('ignores a late failure of the tab left behind', async () => {
    const wrapper = await mountPage();
    let failAcknowledged;
    CrmAiAgentsAPI.getHandoffs
      .mockReturnValueOnce(
        new Promise((_, reject) => {
          failAcknowledged = reject;
        })
      )
      .mockResolvedValueOnce({ data: { payload: [] } });

    await wrapper.get('[data-testid="tab-acknowledged"]').trigger('click');
    await wrapper.get('[data-testid="tab-released"]').trigger('click');
    await flushPromises();
    failAcknowledged(new Error('offline'));
    await flushPromises();

    expect(wrapper.find('[role="alert"]').exists()).toBe(false);
    expect(wrapper.get('[data-testid="crm-alerts-empty"]').text()).toContain(
      'CRM_ALERTS.EMPTY.RELEASED'
    );
  });

  it('shows who attended and the history without actions', async () => {
    const wrapper = await mountPage();

    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: {
        payload: [
          alertRow({
            status: 'acknowledged',
            acknowledged_by_name: 'Ana',
            acknowledged_at: '2026-12-17T10:05:00Z',
          }),
        ],
      },
    });
    await wrapper.get('[data-testid="tab-acknowledged"]').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.getHandoffs).toHaveBeenLastCalledWith({
      status: ['acknowledged'],
    });
    expect(wrapper.get('[data-testid="crm-alert-status"]').text()).toBe(
      'CRM_ALERTS.ATTENDED_BY'
    );
    expect(wrapper.find('[data-testid="crm-alert-attend"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="crm-alert-give-back"]').exists()).toBe(
      false
    );
    expect(wrapper.find('[data-testid="crm-alert-guide"]').exists()).toBe(true);
    expect(
      wrapper.get('[data-testid="crm-alert-actions"]').classes()
    ).toContain('grid-cols-1');

    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [alertRow({ status: 'released', released_at: null })] },
    });
    await wrapper.get('[data-testid="tab-released"]').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-testid="crm-alert-status"]').text()).toBe(
      'CRM_ALERTS.GIVEN_BACK_ON_RESOLVE'
    );
    expect(wrapper.find('[data-testid="crm-alert-give-back"]').exists()).toBe(
      false
    );
  });

  it('shows an empty state and a retry when loading fails', async () => {
    CrmAiAgentsAPI.getHandoffs.mockRejectedValueOnce(new Error('offline'));
    const wrapper = await mountPage();

    expect(wrapper.get('[role="alert"]').text()).toBe('CRM_ALERTS.LOAD_ERROR');

    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
    await wrapper.get('[role="alert"] + button').trigger('click');
    await flushPromises();

    expect(wrapper.get('[data-testid="crm-alerts-empty"]').text()).toContain(
      'CRM_ALERTS.EMPTY.OPEN'
    );
  });

  it('reloads quietly when a live update arrives', async () => {
    const wrapper = await mountPage();
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: {
        payload: [alertRow(), alertRow({ id: 12, conversation_id: 43 })],
      },
    });

    emitter.emit(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, { created: true });
    await flushPromises();

    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
    expect(wrapper.findAll('[data-testid="crm-alert-row"]')).toHaveLength(2);
  });
});

describe('Where each case stands', () => {
  it('says in the list what the case waits for', async () => {
    vi.clearAllMocks();
    mocks.route.query = {};
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
    SupportCasesAPI.list.mockResolvedValue({
      data: {
        payload: [
          caseRow({ id: 7, attention: 'not_sent' }),
          caseRow({ id: 8, status: 'acknowledged', waiting_on: 'customer' }),
          caseRow({ id: 9 }),
        ],
        next_page: null,
      },
    });
    const text = (await mountPage()).text();

    expect(text).toContain('CRM_ALERTS.CASE_STATE.NOT_SENT');
    expect(text).toContain('CRM_ALERTS.CASE_STATE.CUSTOMER');
    expect(text.match(/CASE_STATE/g)).toHaveLength(2);
  });
});

describe('AI spending alerts', () => {
  const budgetRow = (overrides = {}) => ({
    id: 3,
    status: 'open',
    percent: 80,
    month: '2026-12-01',
    budget_cents: 2500,
    spent_cents: 2000.5,
    acknowledged_by_name: null,
    acknowledged_at: null,
    created_at: '2026-12-17T12:00:00Z',
    ...overrides,
  });

  beforeEach(() => {
    vi.clearAllMocks();
    mocks.isAdmin.value = true;
    mocks.route.query = {};
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [alertRow()] },
    });
    noCases();
    CrmAiAgentsAPI.getBudgetAlerts.mockResolvedValue({
      data: { payload: [budgetRow()] },
    });
  });

  afterEach(() => {
    mocks.isAdmin.value = false;
  });

  it('shows administrators the alert, which they close without leaving', async () => {
    CrmAiAgentsAPI.acknowledgeBudgetAlert.mockResolvedValue({});
    const wrapper = await mountPage();

    expect(CrmAiAgentsAPI.getBudgetAlerts).toHaveBeenCalledWith({
      status: 'open',
    });
    expect(
      wrapper
        .findAll('[data-testid="crm-alert-type-filter"] option')
        .map(option => option.element.value)
    ).toEqual(['all', 'handoff', 'case', 'budget']);
    const row = wrapper.get('[data-kind="budget"]');
    expect(row.text()).toContain('CRM_ALERTS.BUDGET.NEAR_LIMIT');
    expect(row.text()).toContain('CRM_ALERTS.BUDGET.NOT_SEEN');
    expect(row.find('[data-testid="crm-alert-conversation"]').exists()).toBe(
      false
    );
    expect(row.find('[data-testid="crm-alert-give-back"]').exists()).toBe(
      false
    );
    expect(row.getComponent(RouterLinkStub).props('to').name).toBe(
      'crm_ai_usage'
    );

    await row.get('[data-testid="crm-alert-budget-seen"]').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.acknowledgeBudgetAlert).toHaveBeenCalledWith(3);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.BUDGET.ACKNOWLEDGED');
    expect(mocks.push).not.toHaveBeenCalled();
    expect(wrapper.find('[data-kind="budget"]').exists()).toBe(false);
    expect(wrapper.find('[data-kind="handoff"]').exists()).toBe(true);
  });

  it('keeps the closed ones in the history, and none among the ones attended', async () => {
    const wrapper = await mountPage();
    await wrapper.get('[data-testid="tab-acknowledged"]').trigger('click');
    await flushPromises();
    expect(CrmAiAgentsAPI.getBudgetAlerts).toHaveBeenCalledTimes(1);
    expect(wrapper.find('[data-kind="budget"]').exists()).toBe(false);

    CrmAiAgentsAPI.getBudgetAlerts.mockResolvedValue({
      data: {
        payload: [
          budgetRow({
            percent: 100,
            status: 'released',
            acknowledged_by_name: 'Ana',
            acknowledged_at: '2026-12-17T12:30:00Z',
          }),
          budgetRow({ id: 4, status: 'released' }),
        ],
      },
    });
    await wrapper.get('[data-testid="tab-released"]').trigger('click');
    await flushPromises();

    const [seen, closed] = wrapper.findAll('[data-kind="budget"]');
    expect(seen.text()).toContain('CRM_ALERTS.BUDGET.LIMIT_REACHED');
    expect(seen.text()).toContain('CRM_ALERTS.BUDGET.SEEN_BY');
    expect(closed.text()).toContain('CRM_ALERTS.BUDGET.CLOSED');
    expect(wrapper.find('[data-testid="crm-alert-budget-seen"]').exists()).toBe(
      false
    );
  });

  it('asks for them neither for agents nor for one conversation', async () => {
    mocks.route.query = { conversation: '42' };
    await mountPage();
    mocks.route.query = {};
    mocks.isAdmin.value = false;
    const wrapper = await mountPage();

    expect(CrmAiAgentsAPI.getBudgetAlerts).not.toHaveBeenCalled();
    expect(
      wrapper
        .find('[data-testid="crm-alert-type-filter"] option[value="budget"]')
        .exists()
    ).toBe(false);
  });
});

describe('Alerts watcher', () => {
  beforeEach(() => vi.clearAllMocks());

  const mountWatcher = async () => {
    const wrapper = mount(CrmAlertsWatcher);
    mounted.push(wrapper);
    await flushPromises();
    return wrapper;
  };

  it('loads the count on start and shows a toast only for a new alert', async () => {
    await mountWatcher();
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');

    emitter.emit(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, {
      created: false,
      handoff: { status: 'acknowledged', contact_name: 'Maria' },
    });
    expect(mocks.alert).not.toHaveBeenCalled();
    expect(mocks.dispatch).toHaveBeenCalledTimes(2);

    emitter.emit(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, {
      created: true,
      handoff: { status: 'open', contact_name: 'Maria' },
    });
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.TOAST', {
      type: 'link',
      to: { name: 'crm_alerts', params: undefined },
      message: 'CRM_ALERTS.TOAST_ACTION',
      duration: 8000,
    });
  });

  it('shows a toast when the AI opens a case, and not when it changes', async () => {
    await mountWatcher();

    emitter.emit(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, {
      created: false,
      support_case: { id: 7, status: 'acknowledged', conversation_id: 50 },
    });
    expect(mocks.alert).not.toHaveBeenCalled();
    expect(mocks.dispatch).toHaveBeenCalledTimes(2);

    emitter.emit(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, {
      created: true,
      support_case: {
        id: 7,
        status: 'open',
        conversation_id: 50,
        title: 'Trocar o tamanho',
      },
    });
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_ALERTS.TOAST_CASE',
      expect.objectContaining({ type: 'link', duration: 8000 })
    );
  });

  it('shows a toast when the AI spending reaches a level', async () => {
    await mountWatcher();
    const updated = (created, percent) =>
      emitter.emit(BUS_EVENTS.CRM_AI_BUDGET_ALERT_UPDATED, {
        created,
        budget_alert: { id: 3, status: created ? 'open' : 'released', percent },
      });

    updated(false, 80);
    expect(mocks.alert).not.toHaveBeenCalled();
    updated(true, 80);
    updated(true, 100);
    expect(mocks.alert.mock.calls.map(([message]) => message)).toEqual([
      'CRM_ALERTS.BUDGET.NEAR_LIMIT',
      'CRM_ALERTS.BUDGET.LIMIT_REACHED',
    ]);
  });

  it('shows a toast when a case needs the team again', async () => {
    await mountWatcher();
    const updated = (attention, status = 'open') =>
      emitter.emit(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, {
        created: false,
        support_case: { id: 7, status, attention, conversation_id: 50 },
      });

    updated('not_sent', 'acknowledged');
    expect(mocks.alert).not.toHaveBeenCalled();
    updated('not_sent');
    updated('customer_answered');
    updated('customer_added');
    expect(mocks.alert.mock.calls.map(([message]) => message)).toEqual([
      'CRM_ALERTS.TOAST_CASE_NOT_SENT',
      'CRM_ALERTS.TOAST_CASE_ANSWERED',
      'CRM_ALERTS.TOAST_CASE_ADDED',
    ]);
  });
});

describe('Devolver à IA com orientação na Central', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    mocks.route.query = {};
    mocks.replace.mockImplementation(({ query }) => {
      mocks.route.query = query;
    });
  });

  it('shows what the AI could not answer above the summary, and passes it to the guidance', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: {
        payload: [
          alertRow({
            pending_question: 'Quais são os benefícios da filiação?',
            summary: 'Associado novo. Quais são os benefícios da filiação?',
          }),
        ],
      },
    });
    SupportCasesAPI.list.mockResolvedValue({
      data: {
        payload: [
          caseRow({
            id: 7,
            pending_question: 'Chega até sexta?',
            details: 'Pediu o prazo.',
          }),
          caseRow({
            id: 8,
            pending_question: 'Trocar o tamanho do pedido',
            created_at: '2026-12-17T09:00:00Z',
          }),
        ],
        next_page: null,
      },
    });
    const wrapper = await mountPage();

    const rows = wrapper.findAll('[data-testid="crm-alert-row"]');
    expect(rows.map(row => row.attributes('data-kind'))).toEqual([
      'case',
      'handoff',
      'case',
    ]);
    const handoffRow = rows[1];
    const question = handoffRow.get('[data-testid="crm-alert-question"]');
    expect(question.text()).toContain('CRM_AI_AGENTS.PENDING_QUESTION.TITLE');
    expect(question.text()).toContain('Quais são os benefícios da filiação?');
    const html = handoffRow.html();
    expect(html.indexOf('crm-alert-question')).toBeLessThan(
      html.indexOf('crm-alert-summary')
    );
    expect(rows[0].get('[data-testid="crm-alert-question"]').text()).toContain(
      'Chega até sexta?'
    );
    // Without its own line, a case falls back to its title, already shown.
    expect(rows[2].find('[data-testid="crm-alert-question"]').exists()).toBe(
      false
    );

    await handoffRow.get('[data-testid="crm-alert-guide"]').trigger('click');
    let dialog = wrapper.get('[data-testid="fake-guidance"]');
    expect(dialog.attributes('data-question')).toBe(
      'Quais são os benefícios da filiação?'
    );
    expect(dialog.attributes('data-summary')).toBe(
      'Associado novo. Quais são os benefícios da filiação?'
    );

    await rows[0].get('[data-testid="crm-alert-guide"]').trigger('click');
    dialog = wrapper.get('[data-testid="fake-guidance"]');
    expect(dialog.attributes('data-question')).toBe('Chega até sexta?');
    expect(dialog.attributes('data-summary')).toBe('Pediu o prazo.');
  });

  it('shows no question line for an alert without one', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [alertRow()] },
    });
    noCases();
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="crm-alert-question"]').exists()).toBe(
      false
    );
    expect(wrapper.get('[data-testid="crm-alert-summary"]').text()).toBe(
      'Quer falar com vendas'
    );
  });

  it('opens the guidance for a handoff and takes it off the list once given back', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValueOnce({
      data: { payload: [alertRow()] },
    });
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
    noCases();
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="crm-alert-guide"]').trigger('click');
    const dialog = wrapper.get('[data-testid="fake-guidance"]');
    expect(dialog.attributes('data-kind')).toBe('handoff');
    expect(dialog.attributes('data-id')).toBe('11');
    expect(dialog.attributes('data-conversation')).toBe('42');

    await wrapper.get('[data-testid="fake-guidance-done"]').trigger('click');
    await flushPromises();
    expect(wrapper.find('[data-testid="crm-alert-row"]').exists()).toBe(false);
    expect(mocks.dispatch).toHaveBeenCalledWith('crmAlerts/fetchSummary');
  });

  it('offers it on cases that can take an answer now', async () => {
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({ data: { payload: [] } });
    SupportCasesAPI.list.mockResolvedValue({
      data: {
        payload: [
          caseRow({ id: 7 }),
          caseRow({ id: 8, status: 'acknowledged', waiting_on: 'customer' }),
          caseRow({ id: 9, status: 'resolved' }),
        ],
        next_page: null,
      },
    });
    const wrapper = await mountPage();

    const rows = wrapper.findAll('[data-testid="crm-alert-row"]');
    const guides = rows.map(row =>
      row.find('[data-testid="crm-alert-guide"]').exists()
    );
    expect(guides.filter(Boolean)).toHaveLength(1);
    expect(
      rows[0].findAll('button').map(button => button.attributes('data-testid'))
    ).toEqual(['crm-alert-take-case', 'crm-alert-guide']);
    expect(
      rows[0].get('[data-testid="crm-alert-actions"]').classes()
    ).toContain('grid-cols-2');
    expect(rows[1].get('[data-testid="crm-alert-case-details"]').text()).toBe(
      'CRM_ALERTS.CASE_DETAILS'
    );
    expect(
      rows[2].find('[data-testid="crm-alert-case-details"]').exists()
    ).toBe(true);

    await wrapper.get('[data-testid="crm-alert-guide"]').trigger('click');
    const dialog = wrapper.get('[data-testid="fake-guidance"]');
    expect(dialog.attributes('data-kind')).toBe('case');
    expect(dialog.attributes('data-id')).toBe('7');
    expect(dialog.attributes('data-conversation')).toBe('50');
  });
});
