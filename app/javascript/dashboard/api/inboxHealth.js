/* global axios */
import ApiClient from './ApiClient';

class InboxHealthAPI extends ApiClient {
  constructor() {
    super('inboxes', { accountScoped: true });
  }

  getHealthStatus(inboxId, { signal } = {}) {
    return axios.get(`${this.url}/${inboxId}/health`, { signal });
  }

  getWhatsappNotices(inboxId) {
    return axios.get(`${this.url}/${inboxId}/whatsapp_account_notices`);
  }

  // FormData with only the changed fields of the WhatsApp business profile.
  updateBusinessProfile(inboxId, formData) {
    return axios.patch(
      `${this.url}/${inboxId}/whatsapp_business_profile`,
      formData
    );
  }

  // Conexão e segurança › Verificar webhook. live: true also asks Meta (read
  // only, no message is sent).
  getWebhookCheck(inboxId, { live = false } = {}) {
    return axios.get(`${this.url}/${inboxId}/whatsapp_webhook_check`, {
      params: live ? { live: true } : {},
    });
  }

  // Conexão e segurança › App ID da Meta. Never returns any secret.
  getMetaApp(inboxId) {
    return axios.get(`${this.url}/${inboxId}/whatsapp_meta_app`);
  }

  // { app_id, app_secret? }: the secret is saved only when Meta confirms it
  // belongs to app_id (422 secret_mismatch otherwise).
  updateMetaApp(inboxId, params) {
    return axios.patch(`${this.url}/${inboxId}/whatsapp_meta_app`, params);
  }

  registerWebhook(inboxId) {
    return axios.post(`${this.url}/${inboxId}/register_webhook`);
  }
}

export default new InboxHealthAPI();
