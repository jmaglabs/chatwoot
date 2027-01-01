/* global axios */
import ApiClient from './ApiClient';

// What the AI agents were asked for and handed in. Each delivery is written with
// the account AI; asking again for a failed one spends it again.
class CrmAiDeliveriesAPI extends ApiClient {
  constructor() {
    super('crm/ai_deliveries', { accountScoped: true });
  }

  get(page = 1) {
    return axios.get(this.url, { params: { page } });
  }

  retry(id) {
    return axios.post(`${this.url}/${id}/retry`);
  }
}

export default new CrmAiDeliveriesAPI();
