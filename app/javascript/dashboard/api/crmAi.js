/* global axios */
import ApiClient from './ApiClient';

// CRM AI settings of the account (its own provider key, model, optional monthly
// limit) and usage history. The key is write-only: only its ending comes back.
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

  getUsages(params = {}) {
    return axios.get(`${this.url}/ai_usages`, { params });
  }
}

export default new CrmAiAPI();
