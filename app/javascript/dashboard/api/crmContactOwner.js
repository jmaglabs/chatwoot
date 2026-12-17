/* global axios */
import ApiClient from './ApiClient';

// Seller who owns a contact ("Vendedor"): everyone reads it, admins change it.
class CrmContactOwnerAPI extends ApiClient {
  constructor() {
    super('crm/contact_owner', { accountScoped: true });
  }

  show(contactId) {
    return axios.get(this.url, { params: { contact_id: contactId } });
  }

  set(contactId, userId) {
    return axios.patch(this.url, { contact_id: contactId, user_id: userId });
  }

  remove(contactId) {
    return axios.delete(this.url, { params: { contact_id: contactId } });
  }
}

export default new CrmContactOwnerAPI();
