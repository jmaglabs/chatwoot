/* global axios */
import ApiClient from './ApiClient';

// LGPD: anonymization of a contact, automatic retention, requests of the
// data subject and the list of anonymized contacts. Administrators only.
class LgpdAPI extends ApiClient {
  constructor() {
    super('lgpd', { accountScoped: true });
  }

  getContactAnonymization(contactId) {
    return axios.get(`${this.baseUrl()}/contacts/${contactId}/anonymization`);
  }

  anonymizeContact(contactId, { reason, confirmation }) {
    return axios.post(`${this.baseUrl()}/contacts/${contactId}/anonymization`, {
      reason,
      confirmation,
    });
  }

  getRetention(months) {
    return axios.get(`${this.url}/retention`, {
      params: months ? { months } : {},
    });
  }

  updateRetention(data) {
    return axios.patch(`${this.url}/retention`, data);
  }

  // The deadline is counted in the day of the person who looks.
  getRequests() {
    const timezone = Intl.DateTimeFormat().resolvedOptions().timeZone;
    return axios.get(`${this.url}/requests`, {
      params: timezone ? { timezone } : {},
    });
  }

  createRequest(data) {
    return axios.post(`${this.url}/requests`, { lgpd_request: data });
  }

  updateRequest(id, data) {
    return axios.patch(`${this.url}/requests/${id}`, { lgpd_request: data });
  }

  getAnonymizations() {
    return axios.get(`${this.url}/anonymizations`);
  }
}

export default new LgpdAPI();
