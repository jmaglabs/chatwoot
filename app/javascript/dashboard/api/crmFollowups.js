/* global axios */
import ApiClient from './ApiClient';

// Follow-up flows of the CRM (administrators edit them) and the follow-ups of
// one conversation (agents start and cancel them from the contact panel).
class CrmFollowupsAPI extends ApiClient {
  constructor() {
    super('crm/followup_flows', { accountScoped: true });
  }

  flowUrl(flowId) {
    return `${this.url}/${flowId}`;
  }

  conversationRunsUrl(conversationId) {
    return `${this.baseUrl()}/conversations/${conversationId}/crm_followup_runs`;
  }

  duplicate(flowId) {
    return axios.post(`${this.flowUrl(flowId)}/duplicate`);
  }

  getRuns(flowId) {
    return axios.get(`${this.flowUrl(flowId)}/runs`);
  }

  getConversationRuns(conversationId) {
    return axios.get(this.conversationRunsUrl(conversationId));
  }

  startConversationRun(conversationId, flowId) {
    return axios.post(this.conversationRunsUrl(conversationId), {
      flow_id: flowId,
    });
  }

  cancelConversationRun(conversationId, runId) {
    return axios.post(
      `${this.conversationRunsUrl(conversationId)}/${runId}/cancel`
    );
  }
}

export default new CrmFollowupsAPI();
