/* global axios */
import ApiClient from './ApiClient';

// Lead rules of the CRM: when a contact is marked as a lead. Only
// administrators manage them.
class CrmLeadRulesAPI extends ApiClient {
  constructor() {
    super('crm/lead_rules', { accountScoped: true });
  }

  countExistingContacts(ruleId) {
    return axios.get(`${this.url}/${ruleId}/existing_contacts`);
  }

  markExistingContacts(ruleId) {
    return axios.post(`${this.url}/${ruleId}/existing_contacts`);
  }
}

export default new CrmLeadRulesAPI();
