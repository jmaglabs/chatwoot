/* global axios */
import ApiClient from './ApiClient';

// "Bloquear IA" of one contact: the AI never answers this person, in any inbox.
class ContactAiBlockAPI extends ApiClient {
  constructor() {
    super('contacts', { accountScoped: true });
  }

  blockUrl(contactId) {
    return `${this.url}/${contactId}/crm_ai_block`;
  }

  // => { contact_id, ai_blocked, created_at, created_by: { id, name } | null }
  get(contactId) {
    return axios.get(this.blockUrl(contactId));
  }

  block(contactId) {
    return axios.post(this.blockUrl(contactId));
  }

  unblock(contactId) {
    return axios.delete(this.blockUrl(contactId));
  }
}

export default new ContactAiBlockAPI();
