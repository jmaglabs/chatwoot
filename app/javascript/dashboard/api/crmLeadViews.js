import ApiClient from './ApiClient';

// Saved views of the leads page: get lists the own and the shared ones;
// create, update and delete come from ApiClient.
class CrmLeadViewsAPI extends ApiClient {
  constructor() {
    super('crm/lead_views', { accountScoped: true });
  }
}

export default new CrmLeadViewsAPI();
