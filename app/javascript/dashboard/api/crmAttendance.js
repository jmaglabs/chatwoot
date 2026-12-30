/* global axios */
import ApiClient from './ApiClient';

// Atendimento: conversations by who has them (nobody, the AI, me, the team), and
// what the AI asked a person for, with "Assumir" and "Transferir".
// type narrows what the AI asks (tab guidance: handoff, case) and Pendências;
// late (4, 24 or 48) keeps only who waits for more hours than that;
// conversationId shows that conversation alone, whatever the tab. assigneeId, teamId and inboxId narrow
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
    late,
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
        late: late || undefined,
      },
    });
  }

  // takeOver: an administrator takes it from the colleague who has it.
  take(id, { takeOver = false } = {}) {
    return axios.post(
      `${this.url}/${id}/take`,
      takeOver ? { take_over: true } : undefined
    );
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
