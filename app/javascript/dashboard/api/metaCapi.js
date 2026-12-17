/* global axios */
import ApiClient from './ApiClient';

// Meta Conversions API of the account: token (write-only), data terms, test
// code, sending switch, the Meta dataset of each WhatsApp inbox and the send
// history of the conversion events.
class MetaCapiAPI extends ApiClient {
  constructor() {
    super('crm/meta_connection', { accountScoped: true });
  }

  getSettings() {
    return axios.get(this.url);
  }

  updateSettings(data) {
    return axios.patch(this.url, { meta_connection: data });
  }

  checkToken() {
    return axios.post(`${this.url}/check_token`);
  }

  sendTestEvent(inboxId) {
    return axios.post(`${this.url}/test_event`, { inbox_id: inboxId });
  }

  updateInbox(inboxId, data) {
    return axios.patch(`${this.url}/inboxes/${inboxId}`, {
      meta_dataset: data,
    });
  }

  linkDataset(inboxId) {
    return axios.post(`${this.url}/inboxes/${inboxId}/link_dataset`);
  }

  // Send history: { status, meta_event, page }.
  getEvents(params = {}) {
    return axios.get(`${this.url}/events`, { params });
  }

  resendEvent(eventId) {
    return axios.post(`${this.url}/events/${eventId}/resend`);
  }
}

export default new MetaCapiAPI();
