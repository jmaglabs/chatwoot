/* global axios */
import ApiClient from './ApiClient';

// Received WhatsApp Cloud API calls. The browser only sends its SDP answer;
// Chatwoot talks to Meta with the inbox token, which never reaches the browser.
class WhatsappVoiceCallsAPI extends ApiClient {
  constructor() {
    super('whatsapp_voice_calls', { accountScoped: true });
  }

  ringing() {
    return axios.get(this.url);
  }

  preAccept(callId, sdpAnswer) {
    return axios.post(`${this.url}/${callId}/pre_accept`, {
      sdp_answer: sdpAnswer,
    });
  }

  accept(callId) {
    return axios.post(`${this.url}/${callId}/accept`);
  }

  reject(callId) {
    return axios.post(`${this.url}/${callId}/reject`);
  }

  terminate(callId) {
    return axios.post(`${this.url}/${callId}/terminate`);
  }

  settingsUrl(inboxId) {
    return `${this.baseUrl()}/inboxes/${inboxId}/whatsapp_voice_call_settings`;
  }

  getSettings(inboxId) {
    return axios.get(this.settingsUrl(inboxId));
  }

  updateSettings(inboxId, enabled) {
    return axios.patch(this.settingsUrl(inboxId), { enabled });
  }
}

export default new WhatsappVoiceCallsAPI();
