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

  getSettings({ signal } = {}) {
    return axios.get(this.url, { signal });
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

  // How many people saw a profile and what they did, day by day.
  getPerformance(profileId, { days, signal } = {}) {
    return axios.get(`${this.profilesUrl}/${profileId}/performance`, {
      params: { days },
      signal,
    });
  }

  // What they searched on Google.
  getKeywords(profileId, { signal } = {}) {
    return axios.get(`${this.profilesUrl}/${profileId}/performance/keywords`, {
      signal,
    });
  }

  // Name, contacts and hours.
  getDetails(profileId, { signal } = {}) {
    return axios.get(`${this.profilesUrl}/${profileId}/details`, { signal });
  }

  // version: of the details the person was looking at. changes: only them.
  updateDetails(profileId, { version, changes }) {
    return axios.patch(`${this.profilesUrl}/${profileId}/details`, {
      version,
      changes,
    });
  }

  getPhotos(profileId, { pageToken, signal } = {}) {
    return axios.get(`${this.profilesUrl}/${profileId}/photos`, {
      params: { page_token: pageToken },
      signal,
    });
  }

  // fileId: of the library.
  addPhoto(profileId, { fileId, category }) {
    return axios.post(`${this.profilesUrl}/${profileId}/photos`, {
      file_id: fileId,
      category,
    });
  }

  deletePhoto(profileId, photoId) {
    return axios.delete(
      `${this.profilesUrl}/${profileId}/photos/${encodeURIComponent(photoId)}`
    );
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
