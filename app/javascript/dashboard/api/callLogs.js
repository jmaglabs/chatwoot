/* global axios */
import ApiClient from './ApiClient';

// "Ligações" page: WhatsApp, phone and video calls of the account in one list
// (GET /api/v1/accounts/:id/call_logs). The server only sends calls of
// conversations that the person can open; administrators get every call.
class CallLogsAPI extends ApiClient {
  constructor() {
    super('call_logs', { accountScoped: true });
  }

  get({ signal, ...params } = {}) {
    return axios.get(this.url, { params, signal });
  }

  // One phone call for its panel: by callId, or the call of a conversation
  // (conversationId, with the messageId of a link to its line).
  twilioCall({ callId, conversationId, messageId } = {}) {
    const params = callId
      ? { call_id: callId }
      : { conversation_id: conversationId, message_id: messageId };
    return axios.get(`${this.url}/twilio_call`, { params });
  }
}

export default new CallLogsAPI();
