/* global axios */
import ApiClient from './ApiClient';

// Funnel campaigns of the CRM (administrators): one message or a follow-up for
// the cards of a funnel. Nothing goes out until start() is called.
class CrmCampaignsAPI extends ApiClient {
  constructor() {
    super('crm/campaigns', { accountScoped: true });
  }

  // Who the audience reaches now (count and a sample). Saves nothing.
  preview(audience) {
    return axios.post(`${this.url}/preview`, { audience });
  }

  start(campaignId) {
    return axios.post(`${this.url}/${campaignId}/start`);
  }

  cancel(campaignId) {
    return axios.post(`${this.url}/${campaignId}/cancel`);
  }
}

export default new CrmCampaignsAPI();
