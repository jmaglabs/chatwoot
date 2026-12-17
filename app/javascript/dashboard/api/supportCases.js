/* global axios */
import ApiClient from './ApiClient';

// Cases of the Central de alertas. Only the AI agent opens a case (the API
// refuses people), so there is no create here.
class SupportCasesAPI extends ApiClient {
  constructor() {
    super('support_cases', { accountScoped: true });
  }

  list(params, signal) {
    return axios.get(this.url, { params, signal });
  }

  summary() {
    return axios.get(`${this.url}/summary`);
  }

  acknowledge(id) {
    return axios.post(`${this.url}/${id}/acknowledge`);
  }

  resolve(id, resolution) {
    return axios.post(`${this.url}/${id}/resolve`, { resolution });
  }
}

export default new SupportCasesAPI();
