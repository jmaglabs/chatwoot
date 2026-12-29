/* global axios */
import ApiClient from './ApiClient';

// Registro de atividades: everything people and the AI did, newest first.
class ActivityLogAPI extends ApiClient {
  constructor() {
    super('activity_log', { accountScoped: true });
  }

  // { since, until (YYYY-MM-DD), type, who, q, records, cursor }
  list(params) {
    return axios.get(this.url, { params });
  }
}

export default new ActivityLogAPI();
