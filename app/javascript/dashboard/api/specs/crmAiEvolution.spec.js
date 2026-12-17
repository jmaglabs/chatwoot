import CrmAiEvolutionAPI from '../crmAiEvolution';

describe('#CrmAiEvolutionAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const axiosMock = { get: vi.fn(() => Promise.resolve()) };

  beforeEach(() => {
    vi.clearAllMocks();
    window.history.pushState({}, '', '/app/accounts/7/crm/ai-evolution');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('fetches the evolution of the chosen period', () => {
    CrmAiEvolutionAPI.show({ days: 7 });
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_evolution',
      { params: { days: 7 } }
    );
  });

  it('uses 30 days by default', () => {
    CrmAiEvolutionAPI.show();
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_evolution',
      { params: { days: 30 } }
    );
  });
});
