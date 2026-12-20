/* global axios */
import ApiClient from './ApiClient';

// AI settings of the account (its own key of each provider, the AI without an
// agent, the defaults of the agents, the web search and the monthly limit) and
// usage history. A key is write-only: only its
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

  // Web search services (Tavily, Firecrawl...). Same answer as getSettings.
  saveWebSearchKey(provider, data) {
    return axios.put(`${this.url}/ai_web_search_keys/${provider}`, {
      crm_ai_web_search_key: data,
    });
  }

  // apiKey: a key typed and not saved yet; empty tests the saved one.
  testWebSearchConnection(provider, apiKey = '') {
    return axios.post(
      `${this.url}/ai_web_search_keys/${provider}/test_connection`,
      apiKey ? { api_key: apiKey } : {}
    );
  }

  removeWebSearchKey(provider) {
    return axios.delete(`${this.url}/ai_web_search_keys/${provider}`);
  }

  getUsages(params = {}) {
    return axios.get(`${this.url}/ai_usages`, { params });
  }
}

export default new CrmAiAPI();
