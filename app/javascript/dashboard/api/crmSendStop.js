/* global axios */
import ApiClient from './ApiClient';

// "Stop sending" rules for automated messages: account settings (exit
// keywords and emergency pause) and the opt-out mark of each contact.
class CrmSendStopAPI extends ApiClient {
  constructor() {
    super('crm/send_settings', { accountScoped: true });
  }

  getSettings() {
    return axios.get(this.url);
  }

  updateSettings(data) {
    return axios.patch(this.url, { crm_send_settings: data });
  }

  pause(reason) {
    return this.updateSettings({ paused: true, pause_reason: reason || null });
  }

  resume() {
    return this.updateSettings({ paused: false });
  }

  optOutUrl(contactId) {
    return `${this.baseUrl()}/contacts/${contactId}/crm_opt_out`;
  }

  getContactOptOut(contactId) {
    return axios.get(this.optOutUrl(contactId));
  }

  markContactOptOut(contactId) {
    return axios.post(this.optOutUrl(contactId));
  }

  removeContactOptOut(contactId) {
    return axios.delete(this.optOutUrl(contactId));
  }
}

export default new CrmSendStopAPI();
