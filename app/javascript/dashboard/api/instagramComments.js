/* global axios */
import ApiClient from './ApiClient';

// "Comentários do Instagram": the threads that Chatwoot keeps and what the team
// does with each comment. InstagramPostsAPI brings them from Instagram.
class InstagramCommentsAPI extends ApiClient {
  constructor() {
    super('instagram_comments', { accountScoped: true });
  }

  get({ signal, ...params } = {}) {
    return axios.get(this.url, { params, signal });
  }

  reply(id, text) {
    return axios.post(`${this.url}/${id}/reply`, { text });
  }

  privateReply(id, text) {
    return axios.post(`${this.url}/${id}/private_reply`, { text });
  }

  // The reply that the AI of an automation suggested, as the person left it.
  approveSuggestion(id, text) {
    return axios.post(`${this.url}/${id}/approve_suggestion`, { text });
  }

  discardSuggestion(id) {
    return axios.post(`${this.url}/${id}/discard_suggestion`);
  }

  hide(id) {
    return axios.post(`${this.url}/${id}/hide`);
  }

  unhide(id) {
    return axios.post(`${this.url}/${id}/unhide`);
  }
}

export default new InstagramCommentsAPI();
