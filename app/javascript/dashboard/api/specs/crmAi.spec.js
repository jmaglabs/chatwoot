import CrmAiAPI from '../crmAi';

describe('#CrmAiAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    put: vi.fn(() => Promise.resolve()),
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

  it('saves the key of one provider', () => {
    const data = { api_key: 'sk-ficticia-f4k3', api_base_url: null };
    CrmAiAPI.saveKey('openai', data);
    expect(axiosMock.put).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_provider_keys/openai',
      { crm_ai_provider_key: data }
    );
  });

  it('tests the connection with the saved key of one provider', () => {
    CrmAiAPI.testConnection('gemini');
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_provider_keys/gemini/test_connection'
    );
  });

  it('removes the key of one provider', () => {
    CrmAiAPI.removeKey('anthropic');
    expect(axiosMock.delete).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_provider_keys/anthropic'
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
