import GoogleBusinessAPI from '../googleBusiness';

describe('#GoogleBusinessAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const base = '/api/v1/accounts/7/google_business_connections';
  const profiles = '/api/v1/accounts/7/google_business_profiles';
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

  it('reads the logins and removes one', () => {
    GoogleBusinessAPI.getSettings();
    GoogleBusinessAPI.removeLogin(3);

    expect(axiosMock.get).toHaveBeenCalledWith(base);
    expect(axiosMock.delete).toHaveBeenCalledWith(`${base}/3`);
  });

  it('asks for one more login, or for the same one again', () => {
    GoogleBusinessAPI.authorize();
    GoogleBusinessAPI.authorize({ connectionId: 3, profileId: 5 });

    expect(axiosMock.post).toHaveBeenNthCalledWith(1, `${base}/authorization`, {
      connection_id: undefined,
      profile_id: undefined,
    });
    expect(axiosMock.post).toHaveBeenNthCalledWith(2, `${base}/authorization`, {
      connection_id: 3,
      profile_id: 5,
    });
  });

  it('lists and adds the profiles of one login', () => {
    GoogleBusinessAPI.getAvailableProfiles(3);
    GoogleBusinessAPI.addProfiles(3, ['locations/1']);

    expect(axiosMock.get).toHaveBeenCalledWith(`${base}/3/available_profiles`);
    expect(axiosMock.post).toHaveBeenCalledWith(
      `${base}/3/available_profiles`,
      { location_names: ['locations/1'] }
    );
  });

  it('reads the posts of one profile, page by page', () => {
    const { signal } = new AbortController();
    GoogleBusinessAPI.getPosts(5, { pageToken: 'next', signal });

    expect(axiosMock.get).toHaveBeenCalledWith(`${profiles}/5/posts`, {
      params: { page_token: 'next' },
      signal,
    });
  });

  it('saves the AI of one profile and removes it', () => {
    const ai = { ai_mode: 'approval', ai_instructions: 'Seja breve' };
    GoogleBusinessAPI.saveAiSettings(5, ai);
    GoogleBusinessAPI.removeProfile(5);

    expect(axiosMock.patch).toHaveBeenCalledWith(`${profiles}/5`, ai);
    expect(axiosMock.delete).toHaveBeenCalledWith(`${profiles}/5`);
  });
});
