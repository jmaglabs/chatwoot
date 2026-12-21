/* global axios */
import ApiClient from './ApiClient';

// Open leads that already have a won card. Administrators only.
class CrmWonCardLeadsAPI extends ApiClient {
  constructor() {
    super('crm/won_card_leads', { accountScoped: true });
  }

  count() {
    return axios.get(this.url);
  }

  convert() {
    return axios.post(this.url);
  }
}

export default new CrmWonCardLeadsAPI();
