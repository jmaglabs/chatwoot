/* global axios */
import ApiClient from './ApiClient';

// Atendimento: conversations waiting for a person, answered by an AI or
// assigned to me, with "Assumir" and "Transferir".
class CrmAttendanceAPI extends ApiClient {
  constructor() {
    super('crm/attendance', { accountScoped: true });
  }

  list({ tab, page = 1 }) {
    return axios.get(this.url, { params: { tab, page } });
  }

  take(id) {
    return axios.post(`${this.url}/${id}/take`);
  }

  targets(id) {
    return axios.get(`${this.url}/${id}/targets`);
  }

  transfer(id, { assigneeId, teamId, note }) {
    return axios.post(`${this.url}/${id}/transfer`, {
      assignee_id: assigneeId || undefined,
      team_id: teamId || undefined,
      note: note || undefined,
    });
  }
}

export default new CrmAttendanceAPI();
