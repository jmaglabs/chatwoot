/* global axios */
import ApiClient from './ApiClient';

// "Analisar período" of the Curador, Auditor e Treinador (Equipe de IA): estimate
// gives how many conversations a reading would take and its cost; start begins
// the reading in the background, only after the person confirmed that cost. A
// reading only creates suggestions: nothing reaches the knowledge before an
// administrator approves.
class CrmKnowledgeLearningAPI extends ApiClient {
  constructor() {
    super('crm/knowledge_learning', { accountScoped: true });
  }

  // { period: '7' | '30' | '90' | 'all' | 'custom', from, to (YYYY-MM-DD, with
  // custom), inbox_ids, max, only: 'learn' | 'evaluate' (without it, both),
  // pending: true also finds what is left to do in the same reading, with
  // statuses, again, provider and model as in CrmConversationAnalysesAPI }
  estimate(params = {}) {
    return axios.get(this.url, { params });
  }

  // the same, with confirmed: true and confirmed_cents (the cost the person saw)
  start(data = {}) {
    return axios.post(this.url, data);
  }

  // Stops the reading a person asked for; what it read stays.
  cancel() {
    return axios.delete(this.url);
  }
}

export default new CrmKnowledgeLearningAPI();
