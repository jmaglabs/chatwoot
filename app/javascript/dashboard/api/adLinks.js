import ApiClient from './ApiClient';

// Tracked links of the Google ads: pages that open a WhatsApp inbox.
class AdLinksAPI extends ApiClient {
  constructor() {
    super('crm/ad_links', { accountScoped: true });
  }
}

export default new AdLinksAPI();
