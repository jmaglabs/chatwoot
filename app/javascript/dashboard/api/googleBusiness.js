/* global axios */
import ApiClient from './ApiClient';

// Google Business Profile login of the account and the profiles it uses. The
// token never comes to the browser.
class GoogleBusinessAPI extends ApiClient {
  constructor() {
    super('google_business_connection', { accountScoped: true });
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

  // Profiles the login reaches, live from Google.
  getProfiles() {
    return axios.get(`${this.url}/profiles`);
  }

  saveProfiles(locationNames) {
    return axios.patch(`${this.url}/profiles`, {
      location_names: locationNames,
    });
  }
}

export default new GoogleBusinessAPI();
