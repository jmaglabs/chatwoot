import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import {
  actions,
  getters,
  mutations,
  SET_CRM_ALERTS_SUMMARY,
} from '../../crmAlerts';

vi.mock('dashboard/api/crmAiAgents', () => ({
  default: { getHandoffSummary: vi.fn() },
}));

describe('crmAlerts store', () => {
  const commit = vi.fn();

  beforeEach(() => vi.clearAllMocks());

  it('loads the summary of alerts', async () => {
    CrmAiAgentsAPI.getHandoffSummary.mockResolvedValue({
      data: { open: 2, acknowledged: 1 },
    });
    await actions.fetchSummary({ commit });

    expect(commit).toHaveBeenCalledWith(SET_CRM_ALERTS_SUMMARY, {
      open: 2,
      acknowledged: 1,
    });
  });

  it('keeps the last count when loading fails', async () => {
    CrmAiAgentsAPI.getHandoffSummary.mockRejectedValue(new Error('offline'));
    await actions.fetchSummary({ commit });

    expect(commit).not.toHaveBeenCalled();
  });

  it('fills missing counts with zero and reads them back', () => {
    const state = { summary: { open: 5, acknowledged: 5 } };
    mutations[SET_CRM_ALERTS_SUMMARY](state, { open: 3 });

    expect(state.summary).toEqual({ open: 3, acknowledged: 0 });
    expect(getters.getOpenCount(state)).toBe(3);
    expect(getters.getSummary(state)).toEqual({ open: 3, acknowledged: 0 });
  });
});
