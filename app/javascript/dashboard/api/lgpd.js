/* global axios */
import ApiClient from './ApiClient';

// LGPD: requests of the data subject. Administrators only.
class LgpdAPI extends ApiClient {
  constructor() {
    super('lgpd', { accountScoped: true });
  }

  getRequests() {
    return axios.get(`${this.url}/requests`);
  }

  createRequest(data) {
    return axios.post(`${this.url}/requests`, { lgpd_request: data });
  }

  updateRequest(id, data) {
    return axios.patch(`${this.url}/requests/${id}`, { lgpd_request: data });
  }
}

export default new LgpdAPI();
