/* global axios */
import ApiClient from './ApiClient';

// PDF exports of one conversation (legal record): list, request and download.
class ConversationExportsAPI extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  exportsUrl(conversationId) {
    return `${this.url}/${conversationId}/exports`;
  }

  list(conversationId) {
    return axios.get(this.exportsUrl(conversationId));
  }

  create(conversationId, options) {
    return axios.post(this.exportsUrl(conversationId), options);
  }

  download(conversationId, exportId) {
    return axios.get(`${this.exportsUrl(conversationId)}/${exportId}/download`);
  }
}

export default new ConversationExportsAPI();
