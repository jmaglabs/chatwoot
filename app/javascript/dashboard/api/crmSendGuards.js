/* global axios */
import ApiClient from './ApiClient';

// Safety brakes of an inbox for automated messages, plus its outbound queue.
class CrmSendGuardsAPI extends ApiClient {
  constructor() {
    super('inboxes', { accountScoped: true });
  }

  guardUrl(inboxId) {
    return `${this.url}/${inboxId}/crm_send_guard`;
  }

  get(inboxId) {
    return axios.get(this.guardUrl(inboxId));
  }

  update(inboxId, data) {
    return axios.patch(this.guardUrl(inboxId), { crm_send_guard: data });
  }

  listOutbound(inboxId, params = {}) {
    return axios.get(`${this.url}/${inboxId}/crm_outbound_messages`, {
      params,
    });
  }
}

export default new CrmSendGuardsAPI();
