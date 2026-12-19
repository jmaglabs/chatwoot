import ApiClient from './ApiClient';

// Company memory: the short facts every AI agent of the account knows.
// Administrators only.
class CrmCompanyMemoriesAPI extends ApiClient {
  constructor() {
    super('crm/company_memories', { accountScoped: true });
  }
}

export default new CrmCompanyMemoriesAPI();
