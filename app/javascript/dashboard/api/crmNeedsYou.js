import ApiClient from './ApiClient';

// What waits for the person on "Precisa de você", in numbers: the menu badge
// and the tabs. The server counts only what the person's permissions open.
class CrmNeedsYouAPI extends ApiClient {
  constructor() {
    super('crm/needs_you', { accountScoped: true });
  }
}

export default new CrmNeedsYouAPI();
