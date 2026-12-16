/* global axios */
import ApiClient from './ApiClient';

// Lead sources of the CRM: public addresses that turn website forms and other
// systems into cards of a funnel. Only administrators manage them.
class CrmLeadSourcesAPI extends ApiClient {
  constructor() {
    super('crm/lead_sources', { accountScoped: true });
  }

  sourceUrl(sourceId) {
    return `${this.url}/${sourceId}`;
  }

  sendTest(sourceId) {
    return axios.post(`${this.sourceUrl(sourceId)}/test`);
  }

  regenerateToken(sourceId) {
    return axios.post(`${this.sourceUrl(sourceId)}/regenerate_token`);
  }

  getEvents(sourceId) {
    return axios.get(`${this.sourceUrl(sourceId)}/events`);
  }
}

export default new CrmLeadSourcesAPI();
