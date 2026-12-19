/* global axios */
import ApiClient from './ApiClient';

// Follow-up flows of the CRM (administrators edit them), the queue with every
// follow-up in progress and the follow-ups of one conversation (agents start,
// pause, resume and cancel them from the contact panel).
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

  getTemplates() {
    return axios.get(`${this.url}/templates`);
  }

  // params: template_id and, when it starts by stage, funnel_id and stage_id.
  createFromTemplate(params) {
    return axios.post(`${this.url}/from_template`, params);
  }

  getRuns(flowId) {
    return axios.get(`${this.flowUrl(flowId)}/runs`);
  }

  queueUrl() {
    return `${this.baseUrl()}/crm/followup_runs`;
  }

  // params: page, q, flow_id and situation.
  getQueue(params = {}) {
    return axios.get(this.queueUrl(), { params });
  }

  // action: pause, resume or cancel.
  changeQueueRun(runId, action) {
    return axios.post(`${this.queueUrl()}/${runId}/${action}`);
  }

  getConversationRuns(conversationId) {
    return axios.get(this.conversationRunsUrl(conversationId));
  }

  startConversationRun(conversationId, flowId) {
    return axios.post(this.conversationRunsUrl(conversationId), {
      flow_id: flowId,
    });
  }

  // action: pause, resume or cancel.
  changeConversationRun(conversationId, runId, action) {
    return axios.post(
      `${this.conversationRunsUrl(conversationId)}/${runId}/${action}`
    );
  }
}

export default new CrmFollowupsAPI();
