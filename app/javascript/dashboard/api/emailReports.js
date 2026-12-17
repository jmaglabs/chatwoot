/* global axios */
import ApiClient from './ApiClient';

// Numbers of the "E-mail" report: email in and out, answer times and what is
// still waiting for an answer (GET /api/v2/accounts/:id/email_report).
class EmailReportsAPI extends ApiClient {
  constructor() {
    super('email_report', { accountScoped: true, apiVersion: 'v2' });
  }

  get(params, signal) {
    return axios.get(this.url, { params, signal });
  }
}

export default new EmailReportsAPI();
