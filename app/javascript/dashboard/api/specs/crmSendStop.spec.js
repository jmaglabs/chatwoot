import CrmSendStopAPI from '../crmSendStop';

describe('#CrmSendStopAPI', () => {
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
    window.history.pushState(
      {},
      '',
      '/app/accounts/7/settings/automated-sends'
    );
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('fetches the account send settings', () => {
    CrmSendStopAPI.getSettings();
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/send_settings'
    );
  });

  it('updates the settings wrapped in crm_send_settings', () => {
    const payload = { opt_out_keywords: ['SAIR'], opt_out_enabled: true };
    CrmSendStopAPI.updateSettings(payload);
    expect(axiosMock.patch).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/send_settings',
      { crm_send_settings: payload }
    );
  });

  it('pauses with a reason and resumes', () => {
    CrmSendStopAPI.pause('Mensagem errada');
    expect(axiosMock.patch).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/send_settings',
      { crm_send_settings: { paused: true, pause_reason: 'Mensagem errada' } }
    );

    CrmSendStopAPI.pause('');
    expect(axiosMock.patch).toHaveBeenLastCalledWith(
      '/api/v1/accounts/7/crm/send_settings',
      { crm_send_settings: { paused: true, pause_reason: null } }
    );

    CrmSendStopAPI.resume();
    expect(axiosMock.patch).toHaveBeenLastCalledWith(
      '/api/v1/accounts/7/crm/send_settings',
      { crm_send_settings: { paused: false } }
    );
  });

  it('reads, marks and removes the opt-out of a contact', () => {
    const url = '/api/v1/accounts/7/contacts/42/crm_opt_out';

    CrmSendStopAPI.getContactOptOut(42);
    expect(axiosMock.get).toHaveBeenCalledWith(url);

    CrmSendStopAPI.markContactOptOut(42);
    expect(axiosMock.post).toHaveBeenCalledWith(url);

    CrmSendStopAPI.removeContactOptOut(42);
    expect(axiosMock.delete).toHaveBeenCalledWith(url);
  });
});
