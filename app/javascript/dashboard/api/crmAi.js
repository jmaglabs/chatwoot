/* global axios */
import ApiClient from './ApiClient';

// AI settings of the account (its own key of each provider, the AI without an
// agent and the monthly limit) and usage history. A key is write-only: only its
// ending comes back. Saving or removing one answers like getSettings.
class CrmAiAPI extends ApiClient {
  constructor() {
    super('crm', { accountScoped: true });
  }

  getSettings() {
    return axios.get(`${this.url}/ai_settings`);
  }

  updateSettings(data) {
    return axios.patch(`${this.url}/ai_settings`, { crm_ai_setting: data });
  }

  saveKey(provider, data) {
    return axios.put(`${this.url}/ai_provider_keys/${provider}`, {
      crm_ai_provider_key: data,
    });
  }

  testConnection(provider) {
    return axios.post(
      `${this.url}/ai_provider_keys/${provider}/test_connection`
    );
  }

  removeKey(provider) {
    return axios.delete(`${this.url}/ai_provider_keys/${provider}`);
  }

  getUsages(params = {}) {
    return axios.get(`${this.url}/ai_usages`, { params });
  }
}

export default new CrmAiAPI();
