/* global axios */
import ApiClient from './ApiClient';

// Numbers of the "IA" report: conversations, handoffs and actions of the AI agents
// (GET /api/v2/accounts/:id/ai_report).
class AiReportsAPI extends ApiClient {
  constructor() {
    super('ai_report', { accountScoped: true, apiVersion: 'v2' });
  }

  get(params, signal) {
    return axios.get(this.url, { params, signal });
  }
}

export default new AiReportsAPI();
