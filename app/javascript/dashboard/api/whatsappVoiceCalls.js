/* global axios */
import ApiClient from './ApiClient';

// WhatsApp Cloud API calls (received and made by agents). The browser only sends
// its SDP; Chatwoot talks to Meta with the inbox token, which never reaches the browser.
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

  // Calls made by the agent ("Ligar" in a conversation).
  outboundStatus(conversationId) {
    return axios.get(`${this.url}/outbound_status`, {
      params: { conversation_id: conversationId },
    });
  }

  // Free text (24 hour window), or `{ template: { name, language }, variables }` for an approved
  // template with the call permission button (works outside the window too).
  requestPermission(conversationId, body, { template, variables } = {}) {
    return axios.post(`${this.url}/request_permission`, {
      conversation_id: conversationId,
      body,
      ...(template ? { template, variables: variables || {} } : {}),
    });
  }

  dial(conversationId, sdpOffer) {
    return axios.post(this.url, {
      conversation_id: conversationId,
      sdp_offer: sdpOffer,
    });
  }

  // Files of a finished call, kept in our storage and sent only to who can see
  // the conversation.
  recording(callId) {
    return axios.get(`${this.url}/${callId}/recording`, {
      responseType: 'blob',
    });
  }

  // The same file as an attachment: the server only sends it to administrators.
  downloadRecording(callId) {
    return axios.get(`${this.url}/${callId}/recording`, {
      params: { download: 1 },
      responseType: 'blob',
    });
  }

  transcript(callId) {
    return axios.get(`${this.url}/${callId}/transcript`);
  }

  settingsUrl(inboxId) {
    return `${this.baseUrl()}/inboxes/${inboxId}/whatsapp_voice_call_settings`;
  }

  getSettings(inboxId) {
    return axios.get(this.settingsUrl(inboxId));
  }

  // `settings` is { enabled }, { outbound_enabled } and/or
  // { capture: { record, transcribe, purpose, language } }.
  updateSettings(inboxId, settings) {
    return axios.patch(this.settingsUrl(inboxId), settings);
  }

  // Calling status of the number at Meta, read on the server with the inbox token.
  getMetaStatus(inboxId) {
    return axios.get(`${this.settingsUrl(inboxId)}/meta_status`);
  }

  // Turns Calling on or off for the number at Meta (administrators only).
  setMetaCalling(inboxId, enabled) {
    return axios.post(`${this.settingsUrl(inboxId)}/meta_calling`, { enabled });
  }

  // Frees the number from another calling system that uses SIP (administrators only).
  turnMetaSipOff(inboxId) {
    return axios.post(`${this.settingsUrl(inboxId)}/meta_sip_off`);
  }
}

export default new WhatsappVoiceCallsAPI();
