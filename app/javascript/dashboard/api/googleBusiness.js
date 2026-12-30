/* global axios */
import ApiClient from './ApiClient';

// Google Business of the account: the logins with Google and, in each one, the
// profiles it brings. Each profile is one connection. The tokens never come to
// the browser. What changes something answers with the same as getSettings.
class GoogleBusinessAPI extends ApiClient {
  constructor() {
    super('google_business_connections', { accountScoped: true });
  }

  get profilesUrl() {
    return `${this.baseUrl()}/google_business_profiles`;
  }

  getSettings() {
    return axios.get(this.url);
  }

  // Address of the Google page that asks for the permission: one more login, or
  // the same one again with connectionId. With profileId, Google comes back to
  // the page of that profile.
  authorize({ connectionId, profileId } = {}) {
    return axios.post(`${this.url}/authorization`, {
      connection_id: connectionId,
      profile_id: profileId,
    });
  }

  // A login without any profile.
  removeLogin(connectionId) {
    return axios.delete(`${this.url}/${connectionId}`);
  }

  // Profiles the login reaches, live from Google.
  getAvailableProfiles(connectionId) {
    return axios.get(`${this.url}/${connectionId}/available_profiles`);
  }

  addProfiles(connectionId, locationNames) {
    return axios.post(`${this.url}/${connectionId}/available_profiles`, {
      location_names: locationNames,
    });
  }

  // What a profile shows on Google now, live from there.
  getPosts(profileId, { pageToken, signal } = {}) {
    return axios.get(`${this.profilesUrl}/${profileId}/posts`, {
      params: { page_token: pageToken },
      signal,
    });
  }

  // What the AI does with the reviews of one profile.
  saveAiSettings(profileId, { ai_mode, ai_instructions }) {
    return axios.patch(`${this.profilesUrl}/${profileId}`, {
      ai_mode,
      ai_instructions,
    });
  }

  removeProfile(profileId) {
    return axios.delete(`${this.profilesUrl}/${profileId}`);
  }
}

export default new GoogleBusinessAPI();
