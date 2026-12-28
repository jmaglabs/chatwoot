/* global axios */
import ApiClient from './ApiClient';

// The posts made here: drafts, scheduled, on their way and failed.
class SocialPublicationsAPI extends ApiClient {
  constructor() {
    super('social/publications', { accountScoped: true });
  }

  get({ signal, ...params } = {}) {
    return axios.get(this.url, { params, signal });
  }

  // action: 'publish', 'cancel', 'retry' or 'confirm'.
  act(id, action, params = {}) {
    return axios.post(`${this.url}/${id}/${action}`, params);
  }
}

export default new SocialPublicationsAPI();
