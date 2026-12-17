import CrmCampaignsAPI from '../crmCampaigns';
import ApiClient from '../ApiClient';

describe('#CrmCampaignsAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    vi.clearAllMocks();
    window.history.pushState({}, '', '/app/accounts/7/crm/campaigns');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('is an account scoped client of the campaigns', () => {
    expect(CrmCampaignsAPI).toBeInstanceOf(ApiClient);
    expect(CrmCampaignsAPI.url).toBe('/api/v1/accounts/7/crm/campaigns');
  });

  it('lists, shows, creates, updates and deletes', () => {
    CrmCampaignsAPI.get();
    CrmCampaignsAPI.show(3);
    CrmCampaignsAPI.create({ name: 'Retomar' });
    CrmCampaignsAPI.update(3, { name: 'Outro' });
    CrmCampaignsAPI.delete(3);

    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/campaigns'
    );
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/campaigns/3'
    );
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/campaigns',
      { name: 'Retomar' }
    );
    expect(axiosMock.patch).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/campaigns/3',
      { name: 'Outro' }
    );
    expect(axiosMock.delete).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/campaigns/3'
    );
  });

  it('previews an audience', () => {
    CrmCampaignsAPI.preview({ funnel_id: 2, stage_ids: [5] });
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/campaigns/preview',
      { audience: { funnel_id: 2, stage_ids: [5] } }
    );
  });

  it('starts and cancels a campaign', () => {
    CrmCampaignsAPI.start(3);
    CrmCampaignsAPI.cancel(3);
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/campaigns/3/start'
    );
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/campaigns/3/cancel'
    );
  });
});
