/* global axios */
import ApiClient from './ApiClient';

// Notes about a contact that the CRM AI uses when it answers that contact.
class CrmContactMemoriesAPI extends ApiClient {
  constructor() {
    super('crm/contact_memories', { accountScoped: true });
  }

  list(contactId) {
    return axios.get(this.url, { params: { contact_id: contactId } });
  }

  add(contactId, content) {
    return axios.post(this.url, { contact_id: contactId, content });
  }

  edit(contactId, id, content) {
    return axios.patch(`${this.url}/${id}`, { contact_id: contactId, content });
  }

  remove(contactId, id) {
    return axios.delete(`${this.url}/${id}`, {
      params: { contact_id: contactId },
    });
  }
}

export default new CrmContactMemoriesAPI();
