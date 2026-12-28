/* global axios */
import ApiClient from './ApiClient';

// The automations of "Comentários do Instagram" (administrators). They are
// always created turned off; `enabled` in the update turns them on or off.
class InstagramCommentAutomationsAPI extends ApiClient {
  constructor() {
    super('instagram_comment_automations', { accountScoped: true });
  }

  runs(id, { signal, ...params } = {}) {
    return axios.get(`${this.url}/${id}/runs`, { params, signal });
  }
}

export default new InstagramCommentAutomationsAPI();
