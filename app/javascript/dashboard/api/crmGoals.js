/* global axios */
import ApiClient from './ApiClient';

// CRM > Metas: monthly goals per seller or team and the month progress.
// `month` is "YYYY-MM"; `funnelId` empty means every funnel.
class CrmGoalsAPI extends ApiClient {
  constructor() {
    super('crm/goals', { accountScoped: true });
  }

  list({ month } = {}) {
    return axios.get(this.url, { params: { month: month || undefined } });
  }

  progress({ month, funnelId } = {}) {
    return axios.get(`${this.url}/progress`, {
      params: { month: month || undefined, funnel_id: funnelId || undefined },
    });
  }
}

export default new CrmGoalsAPI();
