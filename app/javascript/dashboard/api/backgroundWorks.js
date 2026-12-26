import ApiClient from './ApiClient';

// What the account has going on in the background now (read only): readings and
// analyses of the AI, imports and exports. get() => { available, items }.
class BackgroundWorksAPI extends ApiClient {
  constructor() {
    super('background_works', { accountScoped: true });
  }
}

export default new BackgroundWorksAPI();
