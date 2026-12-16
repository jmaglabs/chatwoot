/* global axios */
import ApiClient from './ApiClient';

// CRM AI agents of the account and the conversations they passed to people.
class CrmAiAgentsAPI extends ApiClient {
  constructor() {
    super('crm/ai_agents', { accountScoped: true });
  }

  getHandoffs(params = {}) {
    return axios.get(this.handoffsUrl, { params });
  }

  resolveHandoff(id) {
    return axios.post(`${this.handoffsUrl}/${id}/resolve`);
  }

  get handoffsUrl() {
    return this.url.replace(/\/ai_agents$/, '/ai_handoffs');
  }
}

export default new CrmAiAgentsAPI();
