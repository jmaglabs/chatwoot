import MetaCapiAPI from '../metaCapi';

describe('#MetaCapiAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const base = '/api/v1/accounts/7/crm/meta_connection';
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    vi.clearAllMocks();
    window.history.pushState({}, '', '/app/accounts/7/settings/meta');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('reads and saves the account settings', () => {
    MetaCapiAPI.getSettings();
    MetaCapiAPI.updateSettings({ enabled: true });

    expect(axiosMock.get).toHaveBeenCalledWith(base);
    expect(axiosMock.patch).toHaveBeenCalledWith(base, {
      meta_connection: { enabled: true },
    });
  });

  it('checks the token and sends the test event', () => {
    MetaCapiAPI.checkToken();
    MetaCapiAPI.sendTestEvent(3);

    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/check_token`);
    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/test_event`, {
      inbox_id: 3,
    });
  });

  it('saves and links the dataset of an inbox', () => {
    MetaCapiAPI.updateInbox(3, { dataset_id: '123456' });
    MetaCapiAPI.linkDataset(3);

    expect(axiosMock.patch).toHaveBeenCalledWith(`${base}/inboxes/3`, {
      meta_dataset: { dataset_id: '123456' },
    });
    expect(axiosMock.post).toHaveBeenCalledWith(
      `${base}/inboxes/3/link_dataset`
    );
  });
});
