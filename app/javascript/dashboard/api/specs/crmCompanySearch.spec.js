import crmCompanySearchAPI from '../crmCompanySearch';
import ApiClient from '../ApiClient';

describe('#CrmCompanySearchAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
  };
  const base = '/api/v1/accounts/7/crm/company_search';

  beforeEach(() => {
    window.axios = axiosMock;
    window.history.pushState({}, '', '/app/accounts/7/leads/company-search');
    vi.clearAllMocks();
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', '/');
  });

  it('is an account scoped client for the company search', () => {
    expect(crmCompanySearchAPI).toBeInstanceOf(ApiClient);
    expect(crmCompanySearchAPI.url).toBe(base);
  });

  it('reads the usage, searches a page and creates the chosen leads', () => {
    crmCompanySearchAPI.usage();
    crmCompanySearchAPI.search({ q: 'clínicas em Niterói', page: 2 });
    crmCompanySearchAPI.createLeads({
      query: 'clínicas em Niterói',
      leads: [{ name: '[TESTE] Clínica' }],
    });

    expect(axiosMock.get).toHaveBeenNthCalledWith(1, base);
    expect(axiosMock.get).toHaveBeenNthCalledWith(2, base, {
      params: { q: 'clínicas em Niterói', page: 2 },
    });
    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/leads`, {
      query: 'clínicas em Niterói',
      leads: [{ name: '[TESTE] Clínica' }],
    });
  });
});
