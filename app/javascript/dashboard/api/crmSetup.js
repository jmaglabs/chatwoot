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

  // The assistant of the first agent: the next question, then a proposal.
  // Nothing is saved until apply, and the agent is created turned off.
  assistant(messages, provider) {
    return axios.post(`${this.url}/assistant`, { messages, provider });
  }

  proposal(messages, provider) {
    return axios.post(`${this.url}/proposal`, { messages, provider });
  }

  apply(payload) {
    return axios.post(`${this.url}/apply`, payload);
  }
}

export default new CrmSetupAPI();
