import shortLinksAPI from '../shortLinks';
import ApiClient from '../ApiClient';

describe('#ShortLinksAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };
  const url = '/api/v1/accounts/7/short_links';

  beforeEach(() => {
    window.axios = axiosMock;
    window.history.pushState({}, '', '/app/accounts/7/short-links');
    vi.clearAllMocks();
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', '/');
  });

  it('is an account scoped client for the short links', () => {
    expect(shortLinksAPI).toBeInstanceOf(ApiClient);
    expect(shortLinksAPI.url).toBe(url);
  });

  it('lists the links with the search, the filters and the page', () => {
    const { signal } = new AbortController();
    shortLinksAPI.get({ q: 'promo', state: 'on', page: 2, signal });
    shortLinksAPI.get();

    expect(axiosMock.get).toHaveBeenCalledWith(url, {
      params: { q: 'promo', state: 'on', page: 2 },
      signal,
    });
    expect(axiosMock.get).toHaveBeenCalledWith(url, {
      params: {},
      signal: undefined,
    });
  });

  it('creates, changes and deletes a link', () => {
    shortLinksAPI.create({ destination_url: 'https://www.example.com' });
    shortLinksAPI.update(5, { active: false });
    shortLinksAPI.delete(5);

    expect(axiosMock.post).toHaveBeenCalledWith(url, {
      destination_url: 'https://www.example.com',
    });
    expect(axiosMock.patch).toHaveBeenCalledWith(`${url}/5`, {
      active: false,
    });
    expect(axiosMock.delete).toHaveBeenCalledWith(`${url}/5`);
  });

  it('reads the report of clicks and the campaigns', () => {
    const { signal } = new AbortController();
    shortLinksAPI.report({ days: 7, timezone: 'America/Sao_Paulo', signal });
    shortLinksAPI.campaigns({ signal });
    shortLinksAPI.campaigns();

    expect(axiosMock.get).toHaveBeenCalledWith(`${url}/report`, {
      params: { days: 7, timezone: 'America/Sao_Paulo' },
      signal,
    });
    expect(axiosMock.get).toHaveBeenCalledWith(`${url}/campaigns`, { signal });
    expect(axiosMock.get).toHaveBeenLastCalledWith(`${url}/campaigns`, {
      signal: undefined,
    });
  });
});
