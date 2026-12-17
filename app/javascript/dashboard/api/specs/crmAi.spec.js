import CrmAiAPI from '../crmAi';

describe('#CrmAiAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    vi.clearAllMocks();
    window.history.pushState({}, '', '/app/accounts/7/settings/crm-ai');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('fetches the AI settings of the account', () => {
    CrmAiAPI.getSettings();
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_settings'
    );
  });

  it('updates the AI settings wrapped in crm_ai_setting', () => {
    const payload = { enabled: true, monthly_budget_cents: 5000 };
    CrmAiAPI.updateSettings(payload);
    expect(axiosMock.patch).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_settings',
      { crm_ai_setting: payload }
    );
  });

  it('tests the connection with the saved account key', () => {
    CrmAiAPI.testConnection();
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_settings/test_connection'
    );
  });

  it('removes the account API key', () => {
    CrmAiAPI.removeKey();
    expect(axiosMock.delete).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_settings/api_key'
    );
  });

  it('lists the AI usage with filters and page', () => {
    CrmAiAPI.getUsages({ feature: 'agent', month: '2026-12', page: 2 });
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_usages',
      { params: { feature: 'agent', month: '2026-12', page: 2 } }
    );
  });

  it('lists the AI usage without filters', () => {
    CrmAiAPI.getUsages();
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_usages',
      { params: {} }
    );
  });
});
