/* global axios */
import ApiClient from './ApiClient';

// Locations and existing contacts sent in a conversation.
class SharedAttachmentsAPI extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  conversationUrl(conversationId) {
    return `${this.url}/${conversationId}/shared_attachment`;
  }

  // { can_reply, kinds: ['location', 'contact'], blocked_reason }
  getStatus(conversationId) {
    return axios.get(this.conversationUrl(conversationId));
  }

  sendLocation(conversationId, payload) {
    return axios.post(
      `${this.conversationUrl(conversationId)}/location`,
      payload
    );
  }

  // Only the ids go: the server builds the card from the record.
  sendContacts(conversationId, { contactIds, includeEmail, includeCompany }) {
    return axios.post(`${this.conversationUrl(conversationId)}/contacts`, {
      contact_ids: contactIds,
      include_email: includeEmail,
      include_company: includeCompany,
    });
  }

  // Full Google Maps link of a short one.
  resolveMapLink(conversationId, url) {
    return axios.post(`${this.conversationUrl(conversationId)}/map_link`, {
      url,
    });
  }
}

export default new SharedAttachmentsAPI();
