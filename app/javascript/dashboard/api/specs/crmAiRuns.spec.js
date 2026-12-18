import CrmAiRunsAPI from '../crmAiRuns';

describe('#CrmAiRunsAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const axiosMock = { get: vi.fn(() => Promise.resolve()) };
  const url = '/api/v1/accounts/7/crm/ai_runs';

  beforeEach(() => {
    vi.clearAllMocks();
    window.history.pushState({}, '', '/app/accounts/7/ai-runs');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('sends only the filters in use', () => {
    CrmAiRunsAPI.list();
    expect(axiosMock.get).toHaveBeenCalledWith(url, { params: { page: 1 } });

    CrmAiRunsAPI.list({ failures: true, agentId: 3, days: 7, page: 2 });
    expect(axiosMock.get).toHaveBeenLastCalledWith(url, {
      params: { failures: true, agent_id: 3, days: 7, page: 2 },
    });
  });

  it('fetches one run with its steps', () => {
    CrmAiRunsAPI.show(5);
    expect(axiosMock.get).toHaveBeenCalledWith(`${url}/5`);
  });
});
