/* global axios */
import ApiClient from '../ApiClient';

class WhatsappChannel extends ApiClient {
  constructor() {
    super('whatsapp', { accountScoped: true });
  }

  createEmbeddedSignup(params) {
    return axios.post(`${this.baseUrl()}/whatsapp/authorization`, params);
  }

  reauthorizeWhatsApp({ inboxId, ...params }) {
    return axios.post(`${this.baseUrl()}/whatsapp/authorization`, {
      ...params,
      inbox_id: inboxId,
    });
  }

  previewManualSetup(params) {
    return axios.post(`${this.baseUrl()}/whatsapp/manual/preview`, params);
  }

  connectManualSetup(params) {
    return axios.post(`${this.baseUrl()}/whatsapp/manual/connect`, params);
  }

  getManualWebhookStatus(inboxId) {
    return axios.get(
      `${this.baseUrl()}/whatsapp/manual/${inboxId}/webhook_status`
    );
  }

  setupManualWebhook(inboxId) {
    return axios.post(
      `${this.baseUrl()}/whatsapp/manual/${inboxId}/setup_webhook`
    );
  }

  getWahaSession(inboxId) {
    return axios.get(`${this.baseUrl()}/whatsapp/waha/${inboxId}/session`);
  }

  reconnectWahaSession(inboxId) {
    return axios.post(`${this.baseUrl()}/whatsapp/waha/${inboxId}/reconnect`);
  }

  disconnectWahaSession(inboxId) {
    return axios.post(`${this.baseUrl()}/whatsapp/waha/${inboxId}/disconnect`);
  }
}

export default new WhatsappChannel();
