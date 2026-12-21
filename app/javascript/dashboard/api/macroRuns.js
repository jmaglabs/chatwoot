/* global axios */
import ApiClient from './ApiClient';

// Macros waiting for the customer's silence in a conversation.
class MacroRunsAPI extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  getWaiting(conversationId) {
    return axios.get(`${this.url}/${conversationId}/macro_runs`);
  }

  cancel(conversationId, runId) {
    return axios.post(
      `${this.url}/${conversationId}/macro_runs/${runId}/cancel`
    );
  }
}

export default new MacroRunsAPI();
