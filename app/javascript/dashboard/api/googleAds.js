/* global axios */
import ApiClient from './ApiClient';

// Google Ads login of the account and the ad accounts of the ads report. The
// token never comes to the browser.
class GoogleAdsAPI extends ApiClient {
  constructor() {
    super('crm/google_connection', { accountScoped: true });
  }

  getSettings() {
    return axios.get(this.url);
  }

  // Address of the Google page that asks for the permission.
  authorize() {
    return axios.post(`${this.url}/authorization`);
  }

  disconnect() {
    return axios.delete(this.url);
  }

  // Ad accounts the login can read, live from Google.
  getAdAccounts() {
    return axios.get(`${this.url}/ad_accounts`);
  }

  saveAdAccounts(ids) {
    return axios.patch(`${this.url}/ad_accounts`, { ids });
  }
}

export default new GoogleAdsAPI();
