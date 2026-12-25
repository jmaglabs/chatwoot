/* global axios */
import ApiClient from './ApiClient';

// Atendimento > Pendências: what the AI says is left to do in a conversation
// (situation, reason, next step). Conversations by display id. Everything but
// show is for administrators. Nothing is ever sent to the customer.
// Which ones (estimate and analyzeMany): { ids } (display ids), or
// { inboxIds, since, until, statuses, again }.
const selection = ({ ids, inboxIds, since, until, statuses, again } = {}) => ({
  ids: ids?.length ? ids : undefined,
  inbox_ids: inboxIds?.length ? inboxIds : undefined,
  since: since || undefined,
  until: until || undefined,
  statuses: statuses?.length ? statuses : undefined,
  again: again ? true : undefined,
});

class CrmConversationAnalysesAPI extends ApiClient {
  constructor() {
    super('crm/conversation_analyses', { accountScoped: true });
  }

  show(id) {
    return axios.get(`${this.url}/${id}`);
  }

  // Analyses one conversation now and answers with the result.
  analyze(id, { provider, model } = {}) {
    return axios.post(`${this.url}/${id}/analyze`, { provider, model });
  }

  // The AI choices, the inboxes and the last run.
  choices() {
    return axios.get(`${this.url}/choices`);
  }

  // How many and what it costs, per AI choice.
  estimate(filters) {
    return axios.get(`${this.url}/estimate`, { params: selection(filters) });
  }

  analyzeMany(filters, { provider, model } = {}) {
    return axios.post(`${this.url}/analyze_many`, {
      ...selection(filters),
      provider,
      model,
    });
  }

  progress() {
    return axios.get(`${this.url}/progress`);
  }

  cancel() {
    return axios.post(`${this.url}/cancel`);
  }
}

export default new CrmConversationAnalysesAPI();
