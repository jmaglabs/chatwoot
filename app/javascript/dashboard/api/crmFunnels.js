/* global axios */
import ApiClient from './ApiClient';

// Funnels (Kanban) of the CRM: funnels, stages, members, inboxes, metrics,
// cards ("tasks") and the "Funis" section of a conversation.
class CrmFunnelsAPI extends ApiClient {
  constructor() {
    super('crm/funnels', { accountScoped: true });
  }

  funnelUrl(funnelId) {
    return `${this.url}/${funnelId}`;
  }

  conversationTasksUrl(conversationId) {
    return `${this.baseUrl()}/conversations/${conversationId}/crm_tasks`;
  }

  getStages(funnelId) {
    return axios.get(`${this.funnelUrl(funnelId)}/stages`);
  }

  createStage(funnelId, stage) {
    return axios.post(`${this.funnelUrl(funnelId)}/stages`, stage);
  }

  updateStage(funnelId, stageId, stage) {
    return axios.patch(`${this.funnelUrl(funnelId)}/stages/${stageId}`, stage);
  }

  deleteStage(funnelId, stageId, moveToStageId) {
    return axios.delete(`${this.funnelUrl(funnelId)}/stages/${stageId}`, {
      params: { move_to_stage_id: moveToStageId },
    });
  }

  reorderStages(funnelId, stageIds) {
    return axios.post(`${this.funnelUrl(funnelId)}/stages/reorder`, {
      stage_ids: stageIds,
    });
  }

  getMembers(funnelId) {
    return axios.get(`${this.funnelUrl(funnelId)}/members`);
  }

  updateMembers(funnelId, userIds) {
    return axios.patch(`${this.funnelUrl(funnelId)}/members`, {
      user_ids: userIds,
    });
  }

  getInboxes(funnelId) {
    return axios.get(`${this.funnelUrl(funnelId)}/inboxes`);
  }

  updateInboxes(funnelId, inboxIds) {
    return axios.patch(`${this.funnelUrl(funnelId)}/inboxes`, {
      inbox_ids: inboxIds,
    });
  }

  getMetrics(funnelId, days, signal) {
    return axios.get(`${this.funnelUrl(funnelId)}/metrics`, {
      params: { days },
      signal,
    });
  }

  getTasks(funnelId, params, signal) {
    return axios.get(`${this.funnelUrl(funnelId)}/tasks`, { params, signal });
  }

  getTask(funnelId, taskId) {
    return axios.get(`${this.funnelUrl(funnelId)}/tasks/${taskId}`);
  }

  createTask(funnelId, task) {
    return axios.post(`${this.funnelUrl(funnelId)}/tasks`, task);
  }

  updateTask(funnelId, taskId, task) {
    return axios.patch(`${this.funnelUrl(funnelId)}/tasks/${taskId}`, task);
  }

  deleteTask(funnelId, taskId) {
    return axios.delete(`${this.funnelUrl(funnelId)}/tasks/${taskId}`);
  }

  moveTask(funnelId, taskId, { stageId, position }) {
    return axios.post(`${this.funnelUrl(funnelId)}/tasks/${taskId}/move`, {
      stage_id: stageId,
      position,
    });
  }

  getConversationTasks(conversationId) {
    return axios.get(this.conversationTasksUrl(conversationId));
  }

  addConversationToFunnel(conversationId, { funnelId, stageId }) {
    return axios.post(this.conversationTasksUrl(conversationId), {
      funnel_id: funnelId,
      stage_id: stageId,
    });
  }
}

export default new CrmFunnelsAPI();
