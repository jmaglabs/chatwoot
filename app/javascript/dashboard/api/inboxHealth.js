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

  registerWebhook(inboxId) {
    return axios.post(`${this.url}/${inboxId}/register_webhook`);
  }
}

export default new InboxHealthAPI();
