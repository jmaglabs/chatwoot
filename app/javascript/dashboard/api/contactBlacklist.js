/* global axios */
import ApiClient from './ApiClient';

// Blacklist: the people the account sends nothing to. One contact at a time
// (contact page and conversation) and the whole list (the "Blacklist" page).
class ContactBlacklistAPI extends ApiClient {
  constructor() {
    super('contact_blacklist_entries', { accountScoped: true });
  }

  // { page, q } => { meta: { count, per_page, can_remove }, payload: [entry] }
  list(params) {
    return axios.get(this.url, { params });
  }

  contactUrl(contactId) {
    return `${this.baseUrl()}/contacts/${contactId}/blacklist`;
  }

  // => { contact_id, blacklisted, reason, created_at, created_by, same_person_as, can_remove }
  getContact(contactId) {
    return axios.get(this.contactUrl(contactId));
  }

  addContact(contactId, reason) {
    return axios.post(this.contactUrl(contactId), { reason: reason || null });
  }

  removeContact(contactId) {
    return axios.delete(this.contactUrl(contactId));
  }
}

export default new ContactBlacklistAPI();
