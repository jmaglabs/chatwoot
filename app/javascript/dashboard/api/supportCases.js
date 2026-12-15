/* global axios */
import ApiClient from './ApiClient';

class SupportCasesAPI extends ApiClient {
  constructor() {
    super('support_cases', { accountScoped: true });
  }

  list(params, signal) {
    return axios.get(this.url, { params, signal });
  }

  resolve(id, resolution) {
    return axios.post(`${this.url}/${id}/resolve`, { resolution });
  }
}

export default new SupportCasesAPI();
