import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import { ref } from 'vue';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAlertsPage from '../CrmAlertsPage.vue';
import CrmAlertsWatcher from '../CrmAlertsWatcher.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  push: vi.fn(),
  dispatch: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('vue-router', () => ({ useRouter: () => ({ push: mocks.push }) }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
  useMapGetter: () => ref({ open: 1, acknowledged: 2 }),
}));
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
    CrmAiAgentsAPI.getHandoffs.mockResolvedValue({
      data: { payload: [alertRow()] },
    });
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

  it('gives a conversation back to the AI', async () => {
    CrmAiAgentsAPI.resolveHandoff.mockResolvedValue({});
    const wrapper = await mountPage();

    await wrapper.get('[data-testid="crm-alert-give-back"]').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.resolveHandoff).toHaveBeenCalledWith(11);
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_AI_AGENTS.HANDOFFS.GIVEN_BACK'
    );
    expect(mocks.push).not.toHaveBeenCalled();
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
      true
    );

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
});
