/* global axios */
import ApiClient from './ApiClient';

// Routers: which AI agent answers each subject.
class CrmAiRoutersAPI extends ApiClient {
  constructor() {
    super('crm/ai_routers', { accountScoped: true });
  }

  // Sorts one sentence with what is on the screen. Sends nothing to customers,
  // but uses the credits of the account's AI key.
  test(data) {
    return axios.post(`${this.url}/test`, data);
  }
}

export default new CrmAiRoutersAPI();
