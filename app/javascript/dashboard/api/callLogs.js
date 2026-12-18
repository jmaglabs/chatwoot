/* global axios */
import ApiClient from './ApiClient';

// "Ligações" page: WhatsApp, phone and video calls of the account in one list
// (GET /api/v1/accounts/:id/call_logs). The server only sends calls of
// conversations that the person can open; administrators get every call.
class CallLogsAPI extends ApiClient {
  constructor() {
    super('call_logs', { accountScoped: true });
  }

  get({ signal, ...params } = {}) {
    return axios.get(this.url, { params, signal });
  }
}

export default new CallLogsAPI();
