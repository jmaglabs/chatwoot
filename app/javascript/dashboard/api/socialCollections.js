import ApiClient from './ApiClient';

// The collections of the "Biblioteca".
class SocialCollectionsAPI extends ApiClient {
  constructor() {
    super('social/collections', { accountScoped: true });
  }
}

export default new SocialCollectionsAPI();
