import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import SupportCasesAPI from 'dashboard/api/supportCases';
import {
  actions,
  getters,
  mutations,
  SET_CRM_ALERTS_SUMMARY,
} from '../../crmAlerts';

vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { getHandoffSummary: vi.fn(), getBudgetAlertSummary: vi.fn() },
}));
vi.mock('dashboard/api/supportCases', () => ({
  default: { summary: vi.fn() },
}));

const empty = () => ({
  summary: {
    handoffs: { open: 0, acknowledged: 0 },
    cases: { open: 0, acknowledged: 0 },
    budget: { open: 0, acknowledged: 0 },
  },
});

describe('crmAlerts store', () => {
  const commit = vi.fn();

  beforeEach(() => vi.clearAllMocks());

  it('loads the handoffs and the cases of the alerts', async () => {
    CrmAiAgentsAPI.getHandoffSummary.mockResolvedValue({
      data: { open: 2, acknowledged: 1 },
    });
    SupportCasesAPI.summary.mockResolvedValue({
      data: { open: 3, acknowledged: 0 },
    });
    await actions.fetchSummary({ commit });

    expect(commit).toHaveBeenCalledWith(SET_CRM_ALERTS_SUMMARY, {
      handoffs: { open: 2, acknowledged: 1 },
      cases: { open: 3, acknowledged: 0 },
      budget: {},
    });
    expect(CrmAiAgentsAPI.getBudgetAlertSummary).not.toHaveBeenCalled();
  });

  it('loads the AI spending alerts only for administrators', async () => {
    CrmAiAgentsAPI.getHandoffSummary.mockRejectedValue(new Error('offline'));
    SupportCasesAPI.summary.mockRejectedValue(new Error('offline'));
    CrmAiAgentsAPI.getBudgetAlertSummary.mockResolvedValue({
      data: { open: 1 },
    });
    await actions.fetchSummary({
      commit,
      rootGetters: { getCurrentRole: 'administrator' },
    });

    expect(commit).toHaveBeenCalledWith(SET_CRM_ALERTS_SUMMARY, {
      budget: { open: 1 },
    });
    const state = empty();
    mutations[SET_CRM_ALERTS_SUMMARY](state, { budget: { open: 1 } });
    expect(getters.getOpenCount(state)).toBe(1);
    expect(getters.getSummary(state)).toEqual({ open: 1, acknowledged: 0 });
  });

  it('keeps the last count of a kind that failed', async () => {
    CrmAiAgentsAPI.getHandoffSummary.mockRejectedValue(new Error('offline'));
    SupportCasesAPI.summary.mockResolvedValue({ data: { open: 1 } });
    await actions.fetchSummary({ commit });

    expect(commit).toHaveBeenCalledWith(SET_CRM_ALERTS_SUMMARY, {
      cases: { open: 1 },
      budget: {},
    });

    commit.mockClear();
    SupportCasesAPI.summary.mockRejectedValue(new Error('offline'));
    CrmAiAgentsAPI.getBudgetAlertSummary.mockRejectedValue(
      new Error('offline')
    );
    await actions.fetchSummary({
      commit,
      rootGetters: { getCurrentRole: 'administrator' },
    });
    expect(commit).not.toHaveBeenCalled();
  });

  it('adds both kinds for the sidebar badge and the tabs', () => {
    const state = empty();
    mutations[SET_CRM_ALERTS_SUMMARY](state, {
      handoffs: { open: 3 },
      cases: { open: 2, acknowledged: 4 },
    });
    mutations[SET_CRM_ALERTS_SUMMARY](state, { handoffs: { open: 1 } });

    expect(state.summary.cases).toEqual({ open: 2, acknowledged: 4 });
    expect(getters.getOpenCount(state)).toBe(3);
    expect(getters.getSummary(state)).toEqual({ open: 3, acknowledged: 4 });
  });
});
