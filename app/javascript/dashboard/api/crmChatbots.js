/* global axios */
import ApiClient from './ApiClient';

// Chatbots of the account (administrators). The flow is edited as a draft and
// reaches customers only when it is published. "test" runs the flow on the
// screen and sends nothing.
class CrmChatbotsAPI extends ApiClient {
  constructor() {
    super('crm/chatbots', { accountScoped: true });
  }

  chatbotUrl(chatbotId) {
    return `${this.url}/${chatbotId}`;
  }

  duplicate(chatbotId) {
    return axios.post(`${this.chatbotUrl(chatbotId)}/duplicate`);
  }

  saveDraft(chatbotId, flow) {
    return axios.put(`${this.chatbotUrl(chatbotId)}/draft`, { flow });
  }

  discardDraft(chatbotId) {
    return axios.delete(`${this.chatbotUrl(chatbotId)}/draft`);
  }

  publish(chatbotId) {
    return axios.post(`${this.chatbotUrl(chatbotId)}/publish`);
  }

  // A photo, video, audio or document for a message of this chatbot. Returns
  // what the message block keeps: { blob_id, file_type, name }.
  uploadMedia(chatbotId, file) {
    const data = new FormData();
    data.append('file', file);
    return axios.post(`${this.chatbotUrl(chatbotId)}/media`, data);
  }

  // params: event (start, reply or wake), text, state and the flow on screen.
  test(chatbotId, params) {
    return axios.post(`${this.chatbotUrl(chatbotId)}/test`, params);
  }

  getVersions(chatbotId) {
    return axios.get(`${this.chatbotUrl(chatbotId)}/versions`);
  }

  restoreVersion(chatbotId, versionId) {
    return axios.post(
      `${this.chatbotUrl(chatbotId)}/versions/${versionId}/restore`
    );
  }
}

export default new CrmChatbotsAPI();
