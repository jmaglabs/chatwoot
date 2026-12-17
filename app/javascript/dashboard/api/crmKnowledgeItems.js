import ApiClient from './ApiClient';

// Knowledge base of the account, read by the CRM AI agents and by
// "Sugerir resposta". Administrators only.
class CrmKnowledgeItemsAPI extends ApiClient {
  constructor() {
    super('crm/knowledge_items', { accountScoped: true });
  }
}

export default new CrmKnowledgeItemsAPI();
