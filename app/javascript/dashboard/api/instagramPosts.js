/* global axios */
import ApiClient from './ApiClient';

// The posts of "Comentários do Instagram". `sync` and `syncComments` bring one
// page from Instagram (after: the cursor of the page before) and keep it.
class InstagramPostsAPI extends ApiClient {
  constructor() {
    super('instagram_posts', { accountScoped: true });
  }

  get({ signal, ...params } = {}) {
    return axios.get(this.url, { params, signal });
  }

  sync({ signal, ...params }) {
    return axios.post(`${this.url}/sync`, params, { signal });
  }

  syncComments(id, { signal, ...params }) {
    return axios.post(`${this.url}/${id}/sync_comments`, params, { signal });
  }
}

export default new InstagramPostsAPI();
