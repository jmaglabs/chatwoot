/* global axios */
import ApiClient from './ApiClient';

// Numbers of the "Ligações" report: WhatsApp voice calls of the account
// (GET /api/v2/accounts/:id/call_report).
class CallReportsAPI extends ApiClient {
  constructor() {
    super('call_report', { accountScoped: true, apiVersion: 'v2' });
  }

  get(params, signal) {
    return axios.get(this.url, { params, signal });
  }
}

export default new CallReportsAPI();
