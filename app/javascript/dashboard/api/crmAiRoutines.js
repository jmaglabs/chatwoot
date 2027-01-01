import ApiClient from './ApiClient';

// Requests to the AI agents that repeat at set times.
class CrmAiRoutinesAPI extends ApiClient {
  constructor() {
    super('crm/ai_routines', { accountScoped: true });
  }
}

export default new CrmAiRoutinesAPI();
