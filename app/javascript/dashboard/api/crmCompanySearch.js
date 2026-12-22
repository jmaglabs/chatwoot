/* global axios */
import ApiClient from './ApiClient';

// Leads > Buscar empresas: companies of Google Maps through the Serper.dev key
// of the account, and leads from the chosen ones. Without q, usage() brings
// only the key and the searches of the month (no call to Serper).
class CrmCompanySearchAPI extends ApiClient {
  constructor() {
    super('crm/company_search', { accountScoped: true });
  }

  usage() {
    return axios.get(this.url);
  }

  search({ q, page = 1 }) {
    return axios.get(this.url, { params: { q, page } });
  }

  createLeads({ query, leads }) {
    return axios.post(`${this.url}/leads`, { query, leads });
  }
}

export default new CrmCompanySearchAPI();
