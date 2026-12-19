/* global axios */
import ApiClient from './ApiClient';

// CRM AI agents of the account and the conversations they passed to people.
class CrmAiAgentsAPI extends ApiClient {
  constructor() {
    super('crm/ai_agents', { accountScoped: true });
  }

  // Configuration kept aside: customers see nothing until it is published.
  saveDraft(id, config) {
    return axios.put(`${this.url}/${id}/draft`, config);
  }

  discardDraft(id) {
    return axios.delete(`${this.url}/${id}/draft`);
  }

  publish(id, config) {
    return axios.post(`${this.url}/${id}/publish`, config);
  }

  // One answer for a made-up conversation. Sends nothing to customers, but
  // uses the credits of the account's AI key.
  test(id, data) {
    return axios.post(`${this.url}/${id}/test`, data);
  }

  getVersions(id) {
    return axios.get(`${this.url}/${id}/versions`);
  }

  getVersion(id, versionId) {
    return axios.get(`${this.url}/${id}/versions/${versionId}`);
  }

  restoreVersion(id, versionId) {
    return axios.post(`${this.url}/${id}/versions/${versionId}/restore`);
  }

  getHandoffs(params = {}) {
    return axios.get(this.handoffsUrl, { params });
  }

  getHandoffSummary() {
    return axios.get(`${this.handoffsUrl}/summary`);
  }

  acknowledgeHandoff(id) {
    return axios.post(`${this.handoffsUrl}/${id}/acknowledge`);
  }

  resolveHandoff(id) {
    return axios.post(`${this.handoffsUrl}/${id}/resolve`);
  }

  // Alerts of the AI spending against the monthly limit (administrators only).
  getBudgetAlerts(params = {}) {
    return axios.get(this.budgetAlertsUrl, { params });
  }

  getBudgetAlertSummary() {
    return axios.get(`${this.budgetAlertsUrl}/summary`);
  }

  acknowledgeBudgetAlert(id) {
    return axios.post(`${this.budgetAlertsUrl}/${id}/acknowledge`);
  }

  get budgetAlertsUrl() {
    return this.url.replace(/\/ai_agents$/, '/ai_budget_alerts');
  }

  get handoffsUrl() {
    return this.url.replace(/\/ai_agents$/, '/ai_handoffs');
  }
}

export default new CrmAiAgentsAPI();
