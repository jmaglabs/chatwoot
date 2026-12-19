/* global axios */
import ApiClient from './ApiClient';

// Configuração inicial of the account (administrators): what is already done
// and the answer when finishing or skipping it ('done' or 'skipped').
class CrmSetupAPI extends ApiClient {
  constructor() {
    super('crm/setup', { accountScoped: true });
  }

  get() {
    return axios.get(this.url);
  }

  finish(status) {
    return axios.patch(this.url, { status });
  }
}

export default new CrmSetupAPI();
