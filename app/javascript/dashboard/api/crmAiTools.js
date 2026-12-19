/* global axios */
import ApiClient from './ApiClient';

// Tools of other systems the AI agents may call (Agente de IA > Ferramentas).
// The secret is sent, never read back: the answers only bring its last characters.
class CrmAiToolsAPI extends ApiClient {
  constructor() {
    super('crm/ai_tools', { accountScoped: true });
  }

  // One real call with what is on the form, without saving and without AI.
  // id: of a saved tool, to use its secret when the form leaves it blank.
  test(data) {
    return axios.post(`${this.url}/test`, data);
  }
}

export default new CrmAiToolsAPI();
