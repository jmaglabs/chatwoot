/* global axios */
import ApiClient from './ApiClient';

// What the AI agents did with each customer message (read only).
class CrmAiRunsAPI extends ApiClient {
  constructor() {
    super('crm/ai_runs', { accountScoped: true });
  }

  // failures: only the ones that need attention. days is 1, 7, 30 or 90.
  list({ failures, agentId, days, page = 1 } = {}) {
    const params = { page };
    if (failures) params.failures = true;
    if (agentId) params.agent_id = agentId;
    if (days) params.days = days;
    return axios.get(this.url, { params });
  }
}

export default new CrmAiRunsAPI();
