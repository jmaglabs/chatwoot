/* global axios */
import ApiClient from './ApiClient';

// What matters in the configuration of an agent to read an audio or a photo.
const MEDIA_CONFIG = [
  'provider',
  'model',
  'handoff_message',
  'hear_audio',
  'see_images',
  'read_pdfs',
  'see_videos',
  'route_agent_ids',
];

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

  // An audio, a photo, a PDF or a video for the same conversation: the audio
  // comes back as text, the others as a token. answeringId: agent that received it, if any.
  testMedia(id, { file, config, answeringId }) {
    const data = new FormData();
    data.append('file', file);
    if (answeringId) data.append('answering_id', answeringId);
    MEDIA_CONFIG.forEach(key =>
      [config[key] ?? ''].flat().forEach(value => {
        const name = Array.isArray(config[key]) ? `[${key}][]` : `[${key}]`;
        data.append(`config${name}`, value);
      })
    );
    return axios.post(`${this.url}/${id}/test_media`, data);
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

  // params: guidance (what the AI should know or do; the server requires it
  // while the AI has a doubt).
  resolveHandoff(id, params = {}) {
    return axios.post(`${this.handoffsUrl}/${id}/resolve`, params);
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
