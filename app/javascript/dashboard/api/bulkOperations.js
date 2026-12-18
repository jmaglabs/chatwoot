/* global axios */
import ApiClient from './ApiClient';

class BulkOperationsAPI extends ApiClient {
  constructor() {
    super('bulk_operations', { accountScoped: true });
  }

  // Freezes the marked rows, or everything in the filters, before the confirmation.
  select({ type, ids, filters }) {
    return axios.post(`${this.url}/selection`, {
      type,
      ...(ids ? { ids } : { filters }),
    });
  }
}

export default new BulkOperationsAPI();
