/* global axios */
import ApiClient from './ApiClient';

class CrmRadarAPI extends ApiClient {
  constructor() {
    super('crm_radar', { accountScoped: true });
  }

  list(params, signal) {
    return axios.get(this.url, { params, signal });
  }
}

export default new CrmRadarAPI();
