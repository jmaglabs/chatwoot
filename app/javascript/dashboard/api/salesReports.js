/* global axios */
import ApiClient from './ApiClient';

// Numbers of the "Vendas" report: funnels, leads and ads of the account
// (GET /api/v2/accounts/:id/sales_report).
class SalesReportsAPI extends ApiClient {
  constructor() {
    super('sales_report', { accountScoped: true, apiVersion: 'v2' });
  }

  get(params, signal) {
    return axios.get(this.url, { params, signal });
  }
}

export default new SalesReportsAPI();
