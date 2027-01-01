/* global axios */
import ApiClient from './ApiClient';

// Conversa por voz with the Agente geral. Transcribing and a paid voice use the
// account's AI and voice keys; nothing here sends anything to customers.
class CrmAiVoiceTalkAPI extends ApiClient {
  constructor() {
    super('crm/ai_voice_talk', { accountScoped: true });
  }

  // What is needed before talking, with the prices. Costs nothing.
  getStatus() {
    return axios.get(this.url);
  }

  // One recorded turn -> { text }.
  transcribe(blob) {
    const data = new FormData();
    data.append('audio', blob, 'fala');
    return axios.post(`${this.url}/transcribe`, data);
  }

  // One answer in a paid voice -> { audio (base64), content_type }.
  speak(messageId, agentId) {
    return axios.post(`${this.url}/speak`, {
      message_id: messageId,
      agent_id: agentId,
    });
  }
}

export default new CrmAiVoiceTalkAPI();
