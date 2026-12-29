/* global axios */
import ApiClient from './ApiClient';

// Google Business > Avaliações: the reviews Chatwoot read from Google and the
// public answers of the business. `version` is the one of the review on the
// screen: the server sends nothing when it changed on Google.
class GoogleBusinessReviewsAPI extends ApiClient {
  constructor() {
    super('google_business_reviews', { accountScoped: true });
  }

  get({ signal, ...params } = {}) {
    return axios.get(this.url, { params, signal });
  }

  getSummary() {
    return axios.get(`${this.url}/summary`);
  }

  // Asks the server to read everything again from Google.
  sync() {
    return axios.post(`${this.url}/sync`);
  }

  reply(id, { text, version }) {
    return axios.post(`${this.url}/${id}/reply`, { text, version });
  }

  editReply(id, { text, version }) {
    return axios.patch(`${this.url}/${id}/reply`, { text, version });
  }

  deleteReply(id, { version }) {
    return axios.delete(`${this.url}/${id}/reply`, { data: { version } });
  }

  // Publishes what the AI wrote, as the person left it.
  approveSuggestion(id, { text, version }) {
    return axios.patch(`${this.url}/${id}/suggestion`, { text, version });
  }

  refuseSuggestion(id) {
    return axios.delete(`${this.url}/${id}/suggestion`);
  }

  // The old reviews without an answer: how many, the cost and how the AI is doing.
  getBacklog({ profileId } = {}) {
    return axios.get(`${this.url}/backlog`, {
      params: { profile_id: profileId },
    });
  }

  // count: how many the person confirmed.
  startBacklog({ profileId, count }) {
    return axios.post(`${this.url}/backlog`, { profile_id: profileId, count });
  }

  // Stops the run, whatever its profile. profileId: which one to count again.
  cancelBacklog({ profileId } = {}) {
    return axios.delete(`${this.url}/backlog`, {
      params: { profile_id: profileId },
    });
  }
}

export default new GoogleBusinessReviewsAPI();
