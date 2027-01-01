import CrmNeedsYouAPI from 'dashboard/api/crmNeedsYou';
import {
  actions,
  getters,
  mutations,
  SET_CRM_ALERTS_SUMMARY,
} from '../../crmAlerts';

vi.mock('dashboard/api/crmNeedsYou', () => ({ default: { get: vi.fn() } }));

const empty = () => ({ summary: { total: 0, guidance: 0, decide: 0 } });

describe('crmAlerts store', () => {
  const commit = vi.fn();

  beforeEach(() => vi.clearAllMocks());

  it('loads what waits for the person', async () => {
    CrmNeedsYouAPI.get.mockResolvedValue({
      data: { total: 5, guidance: 2, decide: 3 },
    });

    await actions.fetchSummary({ commit });

    expect(commit).toHaveBeenCalledWith(SET_CRM_ALERTS_SUMMARY, {
      total: 5,
      guidance: 2,
      decide: 3,
    });
  });

  it('keeps the last numbers when the request fails', async () => {
    CrmNeedsYouAPI.get.mockRejectedValue(new Error('offline'));

    await actions.fetchSummary({ commit });

    expect(commit).not.toHaveBeenCalled();
  });

  it('shows the total on the menu and replaces the numbers', () => {
    const state = empty();
    mutations[SET_CRM_ALERTS_SUMMARY](state, { total: 4, decide: 4 });

    expect(getters.getOpenCount(state)).toBe(4);
    expect(getters.getSummary(state)).toEqual({
      total: 4,
      guidance: 0,
      decide: 4,
    });

    mutations[SET_CRM_ALERTS_SUMMARY](state, { total: 1, guidance: 1 });
    expect(getters.getSummary(state)).toEqual({
      total: 1,
      guidance: 1,
      decide: 0,
    });
  });
});
