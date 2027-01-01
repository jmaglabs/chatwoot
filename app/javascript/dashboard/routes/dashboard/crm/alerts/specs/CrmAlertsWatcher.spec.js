import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import CrmAlertsWatcher from '../CrmAlertsWatcher.vue';

const denied = vi.hoisted(() => new Set());
const mocks = vi.hoisted(() => ({ alert: vi.fn(), dispatch: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch: mocks.dispatch }),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({
    accountId: ref(1),
    accountScopedRoute: (name, params, query) => ({ name, params, query }),
  }),
}));

const mounted = [];

const mountWatcher = async props => {
  const wrapper = mount(CrmAlertsWatcher, { props });
  mounted.push(wrapper);
  await flushPromises();
  return wrapper;
};

beforeEach(() => {
  vi.clearAllMocks();
  denied.clear();
});
afterEach(() => mounted.splice(0).forEach(wrapper => wrapper.unmount()));

describe('Alerts watcher', () => {
  it('loads the count on start and links a new alert to Atendimento', async () => {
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
      to: {
        name: 'crm_attendance',
        params: undefined,
        query: { tab: 'guidance' },
      },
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
    expect(mocks.alert).toHaveBeenCalledWith('CRM_ALERTS.TOAST_CASE', {
      type: 'link',
      to: {
        name: 'crm_attendance',
        params: undefined,
        query: { tab: 'guidance', type: 'case' },
      },
      message: 'CRM_ALERTS.TOAST_ACTION',
      duration: 8000,
    });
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
    expect(mocks.alert.mock.calls[0][1].to.query).toBeUndefined();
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

  it('shows no toast for an email conversation, which is not in Atendimento', async () => {
    await mountWatcher();
    mocks.dispatch.mockClear();

    emitter.emit(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, {
      created: true,
      email: true,
      handoff: { status: 'open', contact_name: 'Maria' },
    });
    emitter.emit(BUS_EVENTS.CRM_SUPPORT_CASE_UPDATED, {
      created: true,
      email: true,
      support_case: { id: 7, status: 'open', conversation_id: 50, title: 'X' },
    });

    expect(mocks.alert).not.toHaveBeenCalled();
    expect(mocks.dispatch).toHaveBeenCalledTimes(2);
  });

  it('only keeps the count where the toasts are off', async () => {
    await mountWatcher({ toasts: false });

    emitter.emit(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, {
      created: true,
      handoff: { status: 'open', contact_name: 'Maria' },
    });

    expect(mocks.dispatch).toHaveBeenCalledTimes(2);
    expect(mocks.alert).not.toHaveBeenCalled();
  });

  it('reads the count again every minute and on coming back', async () => {
    vi.useFakeTimers();
    const wrapper = mount(CrmAlertsWatcher);
    mocks.dispatch.mockClear();

    vi.advanceTimersByTime(60000);
    window.dispatchEvent(new Event('focus'));
    expect(mocks.dispatch).toHaveBeenCalledTimes(2);

    wrapper.unmount();
    vi.advanceTimersByTime(60000);
    window.dispatchEvent(new Event('focus'));
    expect(mocks.dispatch).toHaveBeenCalledTimes(2);
    vi.useRealTimers();
  });

  it('shows no toast to who does not have the conversations', async () => {
    denied.add('attendance_view');
    await mountWatcher();

    emitter.emit(BUS_EVENTS.CRM_AI_HANDOFF_UPDATED, {
      created: true,
      handoff: { status: 'open', contact_name: 'Maria' },
    });
    expect(mocks.dispatch).toHaveBeenCalledTimes(2);
    expect(mocks.alert).not.toHaveBeenCalled();
  });
});
