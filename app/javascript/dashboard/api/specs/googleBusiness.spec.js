import GoogleBusinessAPI from '../googleBusiness';

describe('#GoogleBusinessAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const base = '/api/v1/accounts/7/google_business_connection';
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    vi.clearAllMocks();
    window.history.pushState({}, '', '/app/accounts/7/settings/inboxes');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('reads, connects and disconnects the login of the account', () => {
    GoogleBusinessAPI.getSettings();
    GoogleBusinessAPI.authorize();
    GoogleBusinessAPI.disconnect();

    expect(axiosMock.get).toHaveBeenCalledWith(base);
    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/authorization`);
    expect(axiosMock.delete).toHaveBeenCalledWith(base);
  });

  it('lists and saves the profiles', () => {
    GoogleBusinessAPI.getProfiles();
    GoogleBusinessAPI.saveProfiles(['locations/1']);

    expect(axiosMock.get).toHaveBeenCalledWith(`${base}/profiles`);
    expect(axiosMock.patch).toHaveBeenCalledWith(`${base}/profiles`, {
      location_names: ['locations/1'],
    });
  });
});
