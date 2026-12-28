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

  // Agents of the inbox who can receive the call, with who is online or busy.
  transferTargets(callId) {
    return axios.get(`${this.url}/${callId}/transfer_targets`);
  }

  transfer(callId, agentId) {
    return axios.post(`${this.url}/${callId}/transfer`, { agent_id: agentId });
  }

  // "Recusar": the call goes back to who transferred it.
  // `unable`: the browser could not connect, the agent did not refuse it.
  declineTransfer(callId, { unable = false } = {}) {
    return axios.post(`${this.url}/${callId}/decline_transfer`, { unable });
  }

  recordingUrl(callId) {
    return `${this.url}/${callId}/recording`;
  }

  // MP3 of the call as a Blob: an <audio src> cannot send the agent's auth headers.
  // A transferred call has one part per agent.
  recording(callId, part = 0) {
    return axios.get(this.recordingUrl(callId), {
      params: { part },
      responseType: 'blob',
    });
  }

  // The same file as an attachment: the server only sends it to administrators.
  downloadRecording(callId, part = 0) {
    return axios.get(this.recordingUrl(callId), {
      params: { part, download: 1 },
      responseType: 'blob',
    });
  }

  aiTestUrl(inboxId) {
    return `${this.baseUrl()}/inboxes/${inboxId}/twilio_voice_ai_test`;
  }

  // "Testar no navegador": a short-lived OpenAI secret for one test of the inbox AI.
  startAiTest(inboxId) {
    return axios.post(this.aiTestUrl(inboxId));
  }

  // Usage of the test (OpenAI events); the server prices it once, in "Uso da IA".
  finishAiTest(inboxId, { testToken, usage }) {
    return axios.post(`${this.aiTestUrl(inboxId)}/finish`, {
      test_token: testToken,
      usage,
    });
  }
}

export default new TwilioVoiceCallsAPI();
