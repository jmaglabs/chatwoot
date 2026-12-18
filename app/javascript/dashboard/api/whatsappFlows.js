/* global axios */
import ApiClient from './ApiClient';

// WhatsApp Flows of the official API (Cloud) inboxes. Chatwoot talks to Meta
// with the inbox token, which never reaches the browser.
class WhatsappFlowsAPI extends ApiClient {
  constructor() {
    super('whatsapp_flows', { accountScoped: true });
  }

  // Flows of every Cloud inbox of the account (lead rule form).
  getAll() {
    return axios.get(this.url);
  }

  inboxUrl(inboxId) {
    return `${this.baseUrl()}/inboxes/${inboxId}/whatsapp_flows`;
  }

  getForInbox(inboxId) {
    return axios.get(this.inboxUrl(inboxId));
  }

  sync(inboxId) {
    return axios.post(`${this.inboxUrl(inboxId)}/sync`);
  }

  // Admin actions on Meta. Publish and deprecate cannot be undone there.
  create(inboxId, { name, categories, cloneFlowId }) {
    return axios.post(this.inboxUrl(inboxId), {
      name,
      categories,
      clone_flow_id: cloneFlowId || undefined,
    });
  }

  // `local: true` reads only the copy saved in Chatwoot (no call to Meta).
  flowJson(inboxId, flowId, { local = false } = {}) {
    return axios.get(`${this.inboxUrl(inboxId)}/${flowId}/flow_json`, {
      params: local ? { source: 'local' } : undefined,
    });
  }

  uploadJson(inboxId, flowId, flowJson) {
    return axios.post(`${this.inboxUrl(inboxId)}/${flowId}/upload_json`, {
      flow_json: flowJson,
    });
  }

  publish(inboxId, flowId) {
    return axios.post(`${this.inboxUrl(inboxId)}/${flowId}/publish`);
  }

  deprecate(inboxId, flowId) {
    return axios.post(`${this.inboxUrl(inboxId)}/${flowId}/deprecate`);
  }

  // `status` is the one the confirmation was about; when the Flow changed
  // meanwhile, the server refuses instead of doing something else on Meta.
  deleteFlow(inboxId, flowId, status) {
    return axios.delete(`${this.inboxUrl(inboxId)}/${flowId}`, {
      params: { status },
    });
  }

  updateContactMapping(inboxId, flowId, contactMapping) {
    return axios.patch(`${this.inboxUrl(inboxId)}/${flowId}`, {
      contact_mapping: contactMapping,
    });
  }

  conversationUrl(conversationId) {
    return `${this.baseUrl()}/conversations/${conversationId}/whatsapp_flows`;
  }

  getForConversation(conversationId) {
    return axios.get(this.conversationUrl(conversationId));
  }

  send(conversationId, payload) {
    return axios.post(this.conversationUrl(conversationId), payload);
  }
}

export default new WhatsappFlowsAPI();
