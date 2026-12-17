/* global axios */
import ApiClient from './ApiClient';

// Evolução da IA: where the AI agents failed and how they compare with the
// previous period (read only). days is 7, 30 or 90.
class CrmAiEvolutionAPI extends ApiClient {
  constructor() {
    super('crm/ai_evolution', { accountScoped: true });
  }

  show({ days = 30 } = {}) {
    return axios.get(this.url, { params: { days } });
  }
}

export default new CrmAiEvolutionAPI();
