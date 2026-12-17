import ExternalContactLookupAPI from '../../integrations/externalContactLookup';
import ApiClient from '../../ApiClient';

describe('#ExternalContactLookupAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    post: vi.fn(() => Promise.resolve()),
    get: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    window.axios = axiosMock;
    Object.values(axiosMock).forEach(mock => mock.mockClear());
  });

  afterEach(() => {
    window.axios = originalAxios;
  });

  it('creates correct instance', () => {
    expect(ExternalContactLookupAPI).toBeInstanceOf(ApiClient);
    expect(ExternalContactLookupAPI.url).toContain(
      'integrations/external_contact_lookup'
    );
    ['get', 'update', 'regenerateToken', 'test', 'lookup'].forEach(method =>
      expect(ExternalContactLookupAPI).toHaveProperty(method)
    );
  });

  it('saves the settings with the API field names', () => {
    ExternalContactLookupAPI.update({
      enabled: true,
      systemName: 'CRM Exemplo',
      endpointUrl: 'https://crm.example.com/api/chatwoot/lookup',
    });

    expect(axiosMock.patch).toHaveBeenCalledWith(ExternalContactLookupAPI.url, {
      external_contact_lookup: {
        enabled: true,
        system_name: 'CRM Exemplo',
        endpoint_url: 'https://crm.example.com/api/chatwoot/lookup',
      },
    });
  });

  it('regenerates the token', () => {
    ExternalContactLookupAPI.regenerateToken();

    expect(axiosMock.post).toHaveBeenCalledWith(
      `${ExternalContactLookupAPI.url}/regenerate_token`
    );
  });

  it('sends the test data under lookup_test', () => {
    ExternalContactLookupAPI.test({
      phone: '+5511900000000',
      email: 'maria@example.com',
      identifier: 'CLI-0001',
    });

    expect(axiosMock.post).toHaveBeenCalledWith(
      `${ExternalContactLookupAPI.url}/test`,
      {
        lookup_test: {
          phone: '+5511900000000',
          email: 'maria@example.com',
          identifier: 'CLI-0001',
        },
      }
    );
  });

  it('looks up a conversation without refresh by default', () => {
    const signal = new AbortController().signal;
    ExternalContactLookupAPI.lookup(42, { signal });

    expect(axiosMock.get).toHaveBeenCalledWith(
      `${ExternalContactLookupAPI.url}/lookup`,
      { params: { conversation_id: 42 }, signal }
    );
  });

  it('asks the server to skip the cache on refresh', () => {
    ExternalContactLookupAPI.lookup(42, { refresh: true });

    expect(axiosMock.get).toHaveBeenCalledWith(
      `${ExternalContactLookupAPI.url}/lookup`,
      { params: { conversation_id: 42, refresh: true }, signal: undefined }
    );
  });
});
