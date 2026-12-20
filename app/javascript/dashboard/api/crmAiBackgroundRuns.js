/* global axios */
import ApiClient from './ApiClient';

// AI work that does not answer a customer (read only): daily learning,
// review of what the AI could not solve, classifications and so on.
class CrmAiBackgroundRunsAPI extends ApiClient {
  constructor() {
    super('crm/ai_background_runs', { accountScoped: true });
  }

  // kind: one type; date: YYYY-MM-DD (a day); days: 1, 7, 30 or 90.
  list({ kind, date, days } = {}) {
    const params = {};
    if (kind) params.kind = kind;
    if (date) params.date = date;
    else if (days) params.days = days;
    return axios.get(this.url, { params });
  }
}

export default new CrmAiBackgroundRunsAPI();
