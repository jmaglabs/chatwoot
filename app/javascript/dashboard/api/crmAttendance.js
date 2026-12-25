/* global axios */
import ApiClient from './ApiClient';

// Atendimento: conversations waiting for a person (with what the AI passed on),
// answered by an AI or assigned to me, with "Assumir" and "Transferir".
// type narrows the queue (handoff, case, waiting); conversationId shows that
// conversation alone, whatever the tab. assigneeId, teamId and inboxId narrow
// "Com a equipe" (tab team). q searches every tab (name, phone, #number or the
// customer's last message).
class CrmAttendanceAPI extends ApiClient {
  constructor() {
    super('crm/attendance', { accountScoped: true });
  }

  list({
    tab,
    page = 1,
    type,
    conversationId,
    assigneeId,
    teamId,
    inboxId,
    q,
  }) {
    return axios.get(this.url, {
      params: {
        tab,
        page,
        type: type || undefined,
        conversation_id: conversationId || undefined,
        assignee_id: assigneeId || undefined,
        team_id: teamId || undefined,
        inbox_id: inboxId || undefined,
        q: q || undefined,
      },
    });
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
