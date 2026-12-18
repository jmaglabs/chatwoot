/* global axios */
import ApiClient from './ApiClient';

// Ads of the account (one per ad id of the platform) and how each one performs.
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

  // Spend and return of a period (administrators only).
  report(params, signal) {
    return axios.get(`${this.baseUrl()}/crm/ad_report`, { params, signal });
  }

  reportCsv(params) {
    return axios.get(`${this.baseUrl()}/crm/ad_report.csv`, { params });
  }
}

export default new CrmAdsAPI();
