/* global axios */
import ApiClient from './ApiClient';

// AI settings of the account (its own provider key, model, address, optional
// OpenRouter key and monthly limit) and usage history. The key is write-only: only its ending comes back.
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

  testConnection() {
    return axios.post(`${this.url}/ai_settings/test_connection`);
  }

  removeKey() {
    return axios.delete(`${this.url}/ai_settings/api_key`);
  }

  // Optional OpenRouter key (conversation classifier and Captain conditions).
  testOpenRouter() {
    return axios.post(`${this.url}/ai_settings/test_openrouter`);
  }

  removeOpenRouterKey() {
    return axios.delete(`${this.url}/ai_settings/openrouter_api_key`);
  }

  getUsages(params = {}) {
    return axios.get(`${this.url}/ai_usages`, { params });
  }
}

export default new CrmAiAPI();
