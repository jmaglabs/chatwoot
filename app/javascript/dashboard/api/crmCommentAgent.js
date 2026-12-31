/* global axios */
import ApiClient from './ApiClient';

// The comment agent of the account: one per account, so no id.
class CrmCommentAgentAPI extends ApiClient {
  constructor() {
    super('crm/comment_agent', { accountScoped: true });
  }

  show() {
    return axios.get(this.url);
  }

  save(settings) {
    return axios.put(this.url, settings);
  }

  // A reply to a made-up comment. It calls the AI of the account and publishes nothing.
  test(data) {
    return axios.post(`${this.url}/test`, data);
  }
}

export default new CrmCommentAgentAPI();
