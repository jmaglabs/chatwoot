/* global axios */
import ApiClient from './ApiClient';

// AI settings of the account (its own key of each provider, the AI without an
// agent, the defaults of the agents, the web search and the monthly limit) and
// usage history. A key is write-only: only its
// ending comes back. Saving or removing one answers like getSettings.
class CrmAiAPI extends ApiClient {
  constructor() {
    super('crm', { accountScoped: true });
  }

  getSettings() {
    return axios.get(`${this.url}/ai_settings`);
  }

  updateSettings(data) {
    return axios.patch(`${this.url}/ai_settings`, { crm_ai_setting: data });
  }

  // Every agent, router and AI without an agent on the main AI of the account.
  useAccountAi() {
    return axios.post(`${this.url}/ai_settings/use_account_ai`);
  }

  // Keys of an AI provider, one or several: { provider, name, api_key, api_base_url }.
  createKey(data) {
    return axios.post(`${this.url}/ai_provider_keys`, {
      crm_ai_provider_key: data,
    });
  }

  // id: of a key, or the slug of a provider for its first key.
  saveKey(id, data) {
    return axios.put(`${this.url}/ai_provider_keys/${id}`, {
      crm_ai_provider_key: data,
    });
  }

  testConnection(id) {
    return axios.post(`${this.url}/ai_provider_keys/${id}/test_connection`);
  }

  removeKey(id) {
    return axios.delete(`${this.url}/ai_provider_keys/${id}`);
  }

  // Web search services (Tavily, Firecrawl...). Same answer as getSettings.
  saveWebSearchKey(provider, data) {
    return axios.put(`${this.url}/ai_web_search_keys/${provider}`, {
      crm_ai_web_search_key: data,
    });
  }

  // apiKey: a key typed and not saved yet; empty tests the saved one.
  testWebSearchConnection(provider, apiKey = '') {
    return axios.post(
      `${this.url}/ai_web_search_keys/${provider}/test_connection`,
      apiKey ? { api_key: apiKey } : {}
    );
  }

  removeWebSearchKey(provider) {
    return axios.delete(`${this.url}/ai_web_search_keys/${provider}`);
  }

  // Another key of OpenRouter, the only one here with several.
  createVoiceKey(data) {
    return axios.post(`${this.url}/ai_voice_keys`, { crm_ai_voice_key: data });
  }

  // Voice services of the audio replies (ElevenLabs), by slug or, for OpenRouter,
  // by the id of a key. Same answer as getSettings.
  saveVoiceKey(provider, data) {
    return axios.put(`${this.url}/ai_voice_keys/${provider}`, {
      crm_ai_voice_key: data,
    });
  }

  // apiKey: a key typed and not saved yet; empty tests the saved one. Costs nothing.
  testVoiceConnection(provider, apiKey = '') {
    return axios.post(
      `${this.url}/ai_voice_keys/${provider}/test_connection`,
      apiKey ? { api_key: apiKey } : {}
    );
  }

  removeVoiceKey(provider) {
    return axios.delete(`${this.url}/ai_voice_keys/${provider}`);
  }

  // { voices: [{ id, name, description }], error_code } of the account key.
  getVoices(provider) {
    return axios.get(`${this.url}/ai_voices`, { params: { provider } });
  }

  // A paid call: only when the administrator asks. { ok, audio (base64), content_type }.
  voiceSample({ agentId, provider, voiceId, speed }) {
    return axios.post(`${this.url}/ai_voices/sample`, {
      agent_id: agentId,
      voice_provider: provider,
      voice_id: voiceId || null,
      voice_speed: speed,
    });
  }

  // The chat models of OpenRouter with their prices (USD per 1M tokens): a public
  // list, no key and no cost. { models: [{ id, name, input_price, output_price, ... }], error_code }
  // kind: '' (chat), 'image' or 'video' (Imagens e vídeos of the AI agents).
  getModels(provider, kind = '') {
    const params = kind ? { provider, kind } : { provider };
    return axios.get(`${this.url}/ai_models`, { params });
  }

  getUsages(params = {}) {
    return axios.get(`${this.url}/ai_usages`, { params });
  }
}

export default new CrmAiAPI();
