/* global axios */
import ApiClient from './ApiClient';

// The automatic stories: which days, at what times, where and from which files.
class SocialStoryRulesAPI extends ApiClient {
  constructor() {
    super('social/story_rules', { accountScoped: true });
  }

  // What each time gave, the newest first.
  history(id, { signal } = {}) {
    return axios.get(`${this.url}/${id}/history`, { signal });
  }
}

export default new SocialStoryRulesAPI();
