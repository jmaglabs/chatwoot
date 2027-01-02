/* global axios */
import ApiClient from './ApiClient';

// The short links of the account (the Short links system): the links, the
// report of clicks and the campaigns.
class ShortLinksAPI extends ApiClient {
  constructor() {
    super('short_links', { accountScoped: true });
  }

  // params: page, q, state (on | off | expired | limit_reached), campaign,
  // sort (recent | clicks)
  get({ signal, ...params } = {}) {
    return axios.get(this.url, { params, signal });
  }

  // params: days, timezone, short_link_id, campaign
  report({ signal, ...params } = {}) {
    return axios.get(`${this.url}/report`, { params, signal });
  }

  campaigns({ signal } = {}) {
    return axios.get(`${this.url}/campaigns`, { signal });
  }
}

export default new ShortLinksAPI();
