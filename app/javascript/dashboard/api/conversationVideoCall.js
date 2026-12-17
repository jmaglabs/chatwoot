/* global axios */
import ApiClient from './ApiClient';

// Video call room of a conversation. Media goes peer to peer; the API only opens,
// shares and closes the room.
class ConversationVideoCallAPI extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  roomUrl(conversationId) {
    return `${this.url}/${conversationId}/video_call`;
  }

  show(conversationId) {
    return axios.get(this.roomUrl(conversationId));
  }

  start(conversationId) {
    return axios.post(this.roomUrl(conversationId));
  }

  sendLink(conversationId) {
    return axios.post(`${this.roomUrl(conversationId)}/send_link`);
  }

  finish(conversationId) {
    return axios.delete(this.roomUrl(conversationId));
  }
}

export default new ConversationVideoCallAPI();
