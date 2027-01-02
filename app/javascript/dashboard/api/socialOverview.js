/* global axios */
import ApiClient from './ApiClient';

// The overview of the Social media system (Social::Overview): what waits for
// the person and the numbers of a period, already cut by what they may open.
class SocialOverviewAPI extends ApiClient {
  constructor() {
    super('social/overview', { accountScoped: true });
  }

  get({ days, signal } = {}) {
    return axios.get(this.url, { params: { days }, signal });
  }
}

export default new SocialOverviewAPI();
