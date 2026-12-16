import crmLeadSourcesAPI from '../crmLeadSources';
import ApiClient from '../ApiClient';

describe('#CrmLeadSourcesAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };
  const base = '/api/v1/accounts/7/crm/lead_sources';

  beforeEach(() => {
    window.axios = axiosMock;
    window.history.pushState(
      {},
      '',
      '/app/accounts/7/crm/funnels/lead-sources'
    );
    vi.clearAllMocks();
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', '/');
  });

  it('is an account scoped client for the lead sources', () => {
    expect(crmLeadSourcesAPI).toBeInstanceOf(ApiClient);
    expect(crmLeadSourcesAPI.url).toBe(base);
  });

  it('lists, shows, creates, updates and deletes sources', () => {
    crmLeadSourcesAPI.get();
    crmLeadSourcesAPI.show(4);
    crmLeadSourcesAPI.create({ name: 'Site' });
    crmLeadSourcesAPI.update(4, { active: true });
    crmLeadSourcesAPI.delete(4);

    expect(axiosMock.get).toHaveBeenCalledWith(base);
    expect(axiosMock.get).toHaveBeenCalledWith(`${base}/4`);
    expect(axiosMock.post).toHaveBeenCalledWith(base, { name: 'Site' });
    expect(axiosMock.patch).toHaveBeenCalledWith(`${base}/4`, {
      active: true,
    });
    expect(axiosMock.delete).toHaveBeenCalledWith(`${base}/4`);
  });

  it('sends a test lead, makes a new address and lists the deliveries', () => {
    crmLeadSourcesAPI.sendTest(4);
    crmLeadSourcesAPI.regenerateToken(4);
    crmLeadSourcesAPI.getEvents(4);

    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/4/test`);
    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/4/regenerate_token`);
    expect(axiosMock.get).toHaveBeenCalledWith(`${base}/4/events`);
  });
});
