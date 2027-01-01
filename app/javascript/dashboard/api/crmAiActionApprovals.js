/* global axios */
import ApiClient from './ApiClient';

// Actions in other systems that an AI agent asked for and waits for a person
// to allow (agents set to "ask the team first").
class CrmAiActionApprovalsAPI extends ApiClient {
  constructor() {
    super('crm/ai_action_approvals', { accountScoped: true });
  }

  // Approving runs the action right away.
  approve(id) {
    return axios.post(`${this.url}/${id}/approve`);
  }

  reject(id) {
    return axios.post(`${this.url}/${id}/reject`);
  }
}

export default new CrmAiActionApprovalsAPI();
