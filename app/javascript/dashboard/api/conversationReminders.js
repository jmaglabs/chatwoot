/* global axios */
import ApiClient from './ApiClient';

class ConversationRemindersAPI extends ApiClient {
  constructor() {
    super('conversation_reminders', { accountScoped: true });
  }

  list(params, signal) {
    return axios.get(this.url, { params, signal });
  }

  conversationUrl(conversationId) {
    return `${this.baseUrl()}/conversations/${conversationId}/reminders`;
  }

  listForConversation(conversationId, signal) {
    return axios.get(this.conversationUrl(conversationId), { signal });
  }

  create(conversationId, data) {
    return axios.post(this.conversationUrl(conversationId), {
      conversation_reminder: data,
    });
  }

  update(conversationId, id, data) {
    return axios.patch(`${this.conversationUrl(conversationId)}/${id}`, {
      conversation_reminder: data,
    });
  }

  complete(conversationId, id) {
    return axios.post(`${this.conversationUrl(conversationId)}/${id}/complete`);
  }

  destroy(conversationId, id) {
    return axios.delete(`${this.conversationUrl(conversationId)}/${id}`);
  }
}

export default new ConversationRemindersAPI();
