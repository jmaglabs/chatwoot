import crmLeadRulesAPI from '../crmLeadRules';
import ApiClient from '../ApiClient';

describe('#CrmLeadRulesAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
  };
  const base = '/api/v1/accounts/7/crm/lead_rules';

  beforeEach(() => {
    window.axios = axiosMock;
    window.history.pushState({}, '', '/app/accounts/7/crm/funnels/lead-rules');
    vi.clearAllMocks();
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', '/');
  });

  it('is an account scoped client for the lead rules', () => {
    expect(crmLeadRulesAPI).toBeInstanceOf(ApiClient);
    expect(crmLeadRulesAPI.url).toBe(base);
  });

  it('counts and marks the contacts that were already here', () => {
    crmLeadRulesAPI.countExistingContacts(4);
    crmLeadRulesAPI.markExistingContacts(4);

    expect(axiosMock.get).toHaveBeenCalledWith(`${base}/4/existing_contacts`);
    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/4/existing_contacts`);
  });
});
