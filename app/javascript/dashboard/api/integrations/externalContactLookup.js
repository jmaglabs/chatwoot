/* global axios */
import ApiClient from '../ApiClient';

class ExternalContactLookupAPI extends ApiClient {
  constructor() {
    super('integrations/external_contact_lookup', { accountScoped: true });
  }

  update({ enabled, systemName, endpointUrl }) {
    return axios.patch(this.url, {
      external_contact_lookup: {
        enabled,
        system_name: systemName,
        endpoint_url: endpointUrl,
      },
    });
  }

  regenerateToken() {
    return axios.post(`${this.url}/regenerate_token`);
  }

  test({ phone, email, identifier }) {
    return axios.post(`${this.url}/test`, {
      lookup_test: { phone, email, identifier },
    });
  }

  lookup(conversationId, { refresh = false, signal } = {}) {
    const params = { conversation_id: conversationId };
    if (refresh) params.refresh = true;
    return axios.get(`${this.url}/lookup`, { params, signal });
  }
}

export default new ExternalContactLookupAPI();
