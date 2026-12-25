/* global axios */
import ApiClient from './ApiClient';

// "Analisar conversas recentes" of the Curador de conhecimento (Equipe de IA):
// get gives how many conversations a reading would take and its estimated
// cost; create starts the reading in the background. A reading only creates
// suggestions: nothing reaches the knowledge before an administrator approves.
class CrmKnowledgeLearningAPI extends ApiClient {
  constructor() {
    super('crm/knowledge_learning', { accountScoped: true });
  }

  // { period: '7' | '30' | '90' | '365' | 'all', inbox_id }
  estimate(params = {}) {
    return axios.get(this.url, { params });
  }

  // { period, inbox_id, confirmed }
  start(data = {}) {
    return axios.post(this.url, data);
  }
}

export default new CrmKnowledgeLearningAPI();
