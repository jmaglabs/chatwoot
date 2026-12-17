/* global axios */
import ApiClient from './ApiClient';

// "Suggest reply" of the CRM AI: a draft for the reply editor, never sent.
class CrmReplySuggestionAPI extends ApiClient {
  constructor() {
    super('crm/ai_reply_suggestion', { accountScoped: true });
  }

  // { available, reason }: whether a suggestion can be asked now.
  getAvailability() {
    return axios.get(this.url);
  }

  // conversationId is the display id used in the dashboard URLs.
  suggest(conversationId) {
    return axios.post(this.url, { conversation_id: conversationId });
  }
}

export default new CrmReplySuggestionAPI();
