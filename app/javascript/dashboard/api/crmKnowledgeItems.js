/* global axios */
import ApiClient from './ApiClient';

// Knowledge base of the account, read by the CRM AI agents and by
// "Sugerir resposta". Administrators only.
class CrmKnowledgeItemsAPI extends ApiClient {
  constructor() {
    super('crm/knowledge_items', { accountScoped: true });
  }

  // The AI files by subject what nobody filed yet.
  organize() {
    return axios.post(`${this.url}/organize`);
  }
}

export default new CrmKnowledgeItemsAPI();
