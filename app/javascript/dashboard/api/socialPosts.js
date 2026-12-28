/* global axios */
import ApiClient from './ApiClient';

// "Publicações". `sync` brings one page of an inbox from the network (after:
// the cursor of the page before) and keeps it.
class SocialPostsAPI extends ApiClient {
  constructor() {
    super('social/posts', { accountScoped: true });
  }

  get({ signal, ...params } = {}) {
    return axios.get(this.url, { params, signal });
  }

  sync({ signal, ...params }) {
    return axios.post(`${this.url}/sync`, params, { signal });
  }
}

export default new SocialPostsAPI();
