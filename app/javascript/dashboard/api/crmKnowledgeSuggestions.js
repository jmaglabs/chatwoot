/* global axios */
import ApiClient from './ApiClient';

// Self-learning queue: knowledge the daily run found in resolved
// conversations. Nothing reaches the knowledge base before an administrator
// approves it (optionally with edited text).
class CrmKnowledgeSuggestionsAPI extends ApiClient {
  constructor() {
    super('crm/knowledge_suggestions', { accountScoped: true });
  }

  approve(id, data = {}) {
    return axios.post(`${this.url}/${id}/approve`, data);
  }

  reject(id) {
    return axios.post(`${this.url}/${id}/reject`);
  }
}

export default new CrmKnowledgeSuggestionsAPI();
