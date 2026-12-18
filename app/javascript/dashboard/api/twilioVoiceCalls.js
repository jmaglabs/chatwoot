/* global axios */
import ApiClient from './ApiClient';

// "Ligação (Twilio)" inboxes. The browser gets a short-lived access token from Chatwoot
// and talks to Twilio with the Voice JS SDK; the Twilio credentials never reach it.
class TwilioVoiceCallsAPI extends ApiClient {
  constructor() {
    super('twilio_voice_calls', { accountScoped: true });
  }

  // Calls still waiting for an agent (after a page reload).
  ringing() {
    return axios.get(this.url, { params: { ringing: 1 } });
  }

  recent(params = {}) {
    return axios.get(this.url, { params });
  }

  origins() {
    return axios.get(`${this.url}/origins`);
  }

  // Why "Ligar" is off for this inbox and conversation (or number), and the number it dials.
  preflight({ inboxId, conversationId, to } = {}) {
    return axios.get(`${this.url}/preflight`, {
      params: { inbox_id: inboxId, conversation_id: conversationId, to },
    });
  }

  token(inboxId) {
    return axios.get(`${this.url}/token`, { params: { inbox_id: inboxId } });
  }

  dial({ inboxId, conversationId, to } = {}) {
    return axios.post(this.url, {
      inbox_id: inboxId,
      conversation_id: conversationId,
      to,
    });
  }

  accept(callId) {
    return axios.post(`${this.url}/${callId}/accept`);
  }

  hangup(callId) {
    return axios.post(`${this.url}/${callId}/hangup`);
  }

  recordingUrl(callId) {
    return `${this.url}/${callId}/recording`;
  }

  // MP3 of the call as a Blob: an <audio src> cannot send the agent's auth headers.
  recording(callId) {
    return axios.get(this.recordingUrl(callId), { responseType: 'blob' });
  }
}

export default new TwilioVoiceCallsAPI();
