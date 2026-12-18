/* global axios */
import ApiClient from './ApiClient';

const buildParams = params =>
  new URLSearchParams(
    Object.entries(params).filter(
      ([key, value]) => value !== undefined && (value !== '' || key === 'q')
    )
  ).toString();

class CompanyAPI extends ApiClient {
  constructor() {
    super('companies', { accountScoped: true });
  }

  get(params = {}) {
    const { page = 1, sort = 'name', signal, ...filters } = params;
    const query = new URLSearchParams(
      Object.entries({ page, sort, ...filters }).filter(([, value]) => value)
    );
    return axios.get(`${this.url}?${query}`, ...(signal ? [{ signal }] : []));
  }

  search(query = '', page = 1, sort = 'name') {
    const requestURL = `${this.url}/search?${buildParams({ q: query, page, sort })}`;
    return axios.get(requestURL);
  }

  listContacts(id, page = 1, q = undefined) {
    return axios.get(`${this.url}/${id}/contacts?${buildParams({ page, q })}`);
  }

  listNotes(id, page = 1, q = undefined) {
    return axios.get(`${this.url}/${id}/notes?${buildParams({ page, q })}`);
  }

  listConversations(id, page = 1) {
    return axios.get(
      `${this.url}/${id}/conversations?${buildParams({ page })}`
    );
  }

  filterConversations(id, payload, page = 1) {
    return axios.post(`${this.url}/${id}/conversations/filter`, {
      payload,
      page,
    });
  }

  searchContacts(id, query = '', page = 1) {
    const requestURL = `${this.url}/${id}/contacts/search?${buildParams({ q: query, page })}`;
    return axios.get(requestURL);
  }

  createContact(id, payload) {
    return axios.post(`${this.url}/${id}/contacts`, payload);
  }

  removeContact(id, contactId) {
    return axios.delete(`${this.url}/${id}/contacts/${contactId}`);
  }

  destroyCustomAttributes(id, customAttributes) {
    return axios.post(`${this.url}/${id}/destroy_custom_attributes`, {
      custom_attributes: customAttributes,
    });
  }

  enrich(id) {
    return axios.post(`${this.url}/${id}/enrichment`);
  }

  destroyAvatar(id) {
    return axios.delete(`${this.url}/${id}/avatar`);
  }
}

export default new CompanyAPI();
