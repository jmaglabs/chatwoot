/* global axios */
import ApiClient from './ApiClient';

// Creates, edits and deletes message templates of a WhatsApp Cloud inbox at
// Meta. The inbox token never reaches the browser: Chatwoot talks to Meta.
class WhatsappTemplatesAPI extends ApiClient {
  constructor() {
    super('whatsapp_templates', { accountScoped: true });
  }

  inboxUrl(inboxId) {
    return `${this.baseUrl()}/inboxes/${inboxId}/whatsapp_templates`;
  }

  // The sample file of a media header goes with the form, as multipart.
  static body(template, sample) {
    if (!sample) return { template };

    const formData = new FormData();
    formData.append('template', JSON.stringify(template));
    formData.append('header_sample', sample);
    return formData;
  }

  createTemplate(inboxId, template, sample = null) {
    return axios.post(
      this.inboxUrl(inboxId),
      WhatsappTemplatesAPI.body(template, sample)
    );
  }

  updateTemplate(inboxId, templateId, template, sample = null) {
    return axios.patch(
      `${this.inboxUrl(inboxId)}/${templateId}`,
      WhatsappTemplatesAPI.body(template, sample)
    );
  }

  // How many times people of the account sent each template of the inbox. The
  // picker waits for it, so it gives up soon and the list opens without it.
  getUsage(inboxId) {
    return axios.get(
      `${this.baseUrl()}/inboxes/${inboxId}/whatsapp_template_usage`,
      { timeout: 2500 }
    );
  }

  deleteTemplate(inboxId, templateId) {
    return axios.delete(`${this.inboxUrl(inboxId)}/${templateId}`);
  }
}

export default new WhatsappTemplatesAPI();
