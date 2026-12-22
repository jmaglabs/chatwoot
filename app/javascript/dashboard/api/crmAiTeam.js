/* global axios */
import ApiClient from './ApiClient';

// Equipe de IA: the agents of the account, the chats of the Central de IA,
// the daily schedules and the activity log. A question may use the credits
// of the account's AI key; nothing here sends anything to customers.
class CrmAiTeamAPI extends ApiClient {
  constructor(resource) {
    super(`crm/${resource}`, { accountScoped: true });
  }

  // Chats: one more question on a chat.
  ask(id, data) {
    return axios.post(`${this.url}/${id}/ask`, data);
  }

  // Activity log: a person approves or rejects a proposal of an agent.
  approve(id) {
    return axios.post(`${this.url}/${id}/approve`);
  }

  reject(id) {
    return axios.post(`${this.url}/${id}/reject`);
  }

  // Activity log: filters and page.
  list(params = {}) {
    return axios.get(this.url, { params });
  }
}

export const AiTeamAgentsAPI = new CrmAiTeamAPI('ai_team_agents');
export const AiTeamThreadsAPI = new CrmAiTeamAPI('ai_team_threads');
export const AiTeamSchedulesAPI = new CrmAiTeamAPI('ai_team_schedules');
export const AiTeamActivitiesAPI = new CrmAiTeamAPI('ai_team_activities');
