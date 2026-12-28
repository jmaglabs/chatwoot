import ApiClient from './ApiClient';

// The networks a post can go to, and whether each login lets us post.
class SocialConnectionsAPI extends ApiClient {
  constructor() {
    super('social/connections', { accountScoped: true });
  }
}

export default new SocialConnectionsAPI();
