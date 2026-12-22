/* global axios */
import ApiClient from './ApiClient';

export const buildContactParams = (page, sortAttr, label, search) => ({
  include_contact_inboxes: false,
  page,
  sort: sortAttr,
  ...(search ? { q: search } : {}),
  ...(label ? { labels: [label].flat() } : {}),
});

// Leads page: the same contact lists, only with the contacts marked as leads.
const leadsParam = ({ leads } = {}) => (leads ? { leads: true } : {});

class ContactAPI extends ApiClient {
  constructor() {
    super('contacts', { accountScoped: true });
  }

  get(page, sortAttr = 'name', label = '', options = {}) {
    return axios.get(this.url, {
      params: {
        ...buildContactParams(page, sortAttr, label, ''),
        ...leadsParam(options),
      },
      signal: options.signal,
    });
  }

  // Contacts and Leads pages: search, label, situation and advanced filters together.
  list({ queryPayload, ...params }, { signal } = {}) {
    const config = {
      params: { include_contact_inboxes: false, ...params },
      signal,
    };
    return queryPayload
      ? axios.post(`${this.url}/filter`, queryPayload, config)
      : axios.get(this.url, config);
  }

  show(id) {
    return axios.get(`${this.url}/${id}?include_contact_inboxes=false`);
  }

  update(id, data) {
    return axios.patch(`${this.url}/${id}?include_contact_inboxes=false`, data);
  }

  getConversations(contactId, { inboxId, conversationId } = {}) {
    const params = {};
    if (inboxId) params.inbox_id = inboxId;
    if (conversationId) params.conversation_id = conversationId;
    return axios.get(`${this.url}/${contactId}/conversations`, { params });
  }

  getAttachments(contactId, page = 1) {
    return axios.get(`${this.url}/${contactId}/attachments`, {
      params: { page },
    });
  }

  getContactableInboxes(contactId) {
    return axios.get(`${this.url}/${contactId}/contactable_inboxes`);
  }

  getContactLabels(contactId) {
    return axios.get(`${this.url}/${contactId}/labels`);
  }

  initiateCall(contactId, inboxId, conversationId = null) {
    return axios.post(`${this.url}/${contactId}/call`, {
      inbox_id: inboxId,
      conversation_id: conversationId,
    });
  }

  updateContactLabels(contactId, labels) {
    return axios.post(`${this.url}/${contactId}/labels`, { labels });
  }

  search(search = '', page = 1, sortAttr = 'name', label = '', options = {}) {
    return axios.get(`${this.url}/search`, {
      params: {
        ...buildContactParams(page, sortAttr, label, search),
        ...leadsParam(options),
      },
      signal: options.signal,
    });
  }

  // eslint-disable-next-line default-param-last
  filter(page = 1, sortAttr = 'name', queryPayload, options = {}) {
    return axios.post(`${this.url}/filter`, queryPayload, {
      params: {
        ...buildContactParams(page, sortAttr),
        ...leadsParam(options),
      },
      signal: options.signal,
    });
  }

  getLead(contactId, params = {}) {
    return axios.get(`${this.url}/${contactId}/crm_lead`, { params });
  }

  markAsLead(contactId) {
    return axios.post(`${this.url}/${contactId}/crm_lead`);
  }

  // Situation (and why it was lost) or temperature. An empty temperature clears it.
  updateLead(contactId, changes) {
    return axios.patch(`${this.url}/${contactId}/crm_lead`, changes);
  }

  unmarkAsLead(contactId) {
    return axios.delete(`${this.url}/${contactId}/crm_lead`);
  }

  destroyCustomAttributes(contactId, customAttributes) {
    return axios.post(`${this.url}/${contactId}/destroy_custom_attributes`, {
      custom_attributes: customAttributes,
    });
  }

  destroyAvatar(contactId) {
    return axios.delete(`${this.url}/${contactId}/avatar`);
  }
}

export default new ContactAPI();
