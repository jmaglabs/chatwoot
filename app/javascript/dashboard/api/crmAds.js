/* global axios */
import ApiClient from './ApiClient';

// Ads of the account (one per Meta ad id) and how each one performs.
class CrmAdsAPI extends ApiClient {
  constructor() {
    super('crm/ads', { accountScoped: true });
  }

  list(params, signal) {
    return axios.get(this.url, { params, signal });
  }

  find(adId, params, signal) {
    return axios.get(`${this.url}/${adId}`, { params, signal });
  }
}

export default new CrmAdsAPI();
