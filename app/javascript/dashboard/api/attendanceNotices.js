/* global axios */
import ApiClient from './ApiClient';

// What the person is told in a window about who answers a conversation:
// invitations (accept, refuse) and what changed (close, once read).
class AttendanceNoticesAPI extends ApiClient {
  constructor() {
    super('attendance_notices', { accountScoped: true });
  }

  close(ids) {
    return axios.post(`${this.url}/close`, { ids });
  }

  accept(id) {
    return axios.post(`${this.url}/${id}/accept`);
  }

  refuse(id) {
    return axios.post(`${this.url}/${id}/refuse`);
  }
}

export default new AttendanceNoticesAPI();
