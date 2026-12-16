import CrmSendGuardsAPI from '../crmSendGuards';

describe('#CrmSendGuardsAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    vi.clearAllMocks();
    window.history.pushState({}, '', '/app/accounts/7/settings/inboxes/3');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('fetches the safety brakes of an inbox', () => {
    CrmSendGuardsAPI.get(3);
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/inboxes/3/crm_send_guard'
    );
  });

  it('updates the safety brakes wrapped in crm_send_guard', () => {
    const payload = { enabled: true, min_interval_seconds: 30 };
    CrmSendGuardsAPI.update(3, payload);
    expect(axiosMock.patch).toHaveBeenCalledWith(
      '/api/v1/accounts/7/inboxes/3/crm_send_guard',
      { crm_send_guard: payload }
    );
  });

  it('lists the outbound queue with status and page', () => {
    CrmSendGuardsAPI.listOutbound(3, { status: 'queued', page: 2 });
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/inboxes/3/crm_outbound_messages',
      { params: { status: 'queued', page: 2 } }
    );
  });

  it('lists the outbound queue without filters', () => {
    CrmSendGuardsAPI.listOutbound(3);
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/inboxes/3/crm_outbound_messages',
      { params: {} }
    );
  });
});
