/* global axios */
import ApiClient from './ApiClient';

// Feed de Atividades: what happened in the CRM, newest first (read only).
class CrmActivityAPI extends ApiClient {
  constructor() {
    super('crm/activities', { accountScoped: true });
  }

  list({ group, page = 1 } = {}) {
    return axios.get(this.url, { params: { group: group || undefined, page } });
  }
}

export default new CrmActivityAPI();
