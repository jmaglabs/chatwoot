/* global axios */
import ApiClient from './ApiClient';

// "Ver detalhes da mensagem": status, ids, channel, author and dates of one
// message. The server checks access to the conversation on every request.
class MessageDetailsAPI extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  get(conversationId, messageId) {
    return axios.get(
      `${this.url}/${conversationId}/messages/${messageId}/details`
    );
  }
}

export default new MessageDetailsAPI();
