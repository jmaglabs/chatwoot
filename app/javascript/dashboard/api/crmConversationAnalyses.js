/* global axios */
import ApiClient from './ApiClient';

// Atendimento > Pendências: what the AI says is left to do in a conversation
// (situation, reason, next step), only in resolved and snoozed ones. Conversations
// by display id. Everything but show and settle is for administrators. Nothing is ever sent to the customer.
// Which ones (estimate and analyzeMany): { ids } (display ids), or
// { inboxIds, period, from, to, max, statuses, again }: the period as in
// api/crmKnowledgeLearning.js, max '' for as many as one run takes.
const selection = ({
  ids,
  inboxIds,
  period,
  from,
  to,
  max,
  statuses,
  again,
} = {}) => ({
  ids: ids?.length ? ids : undefined,
  inbox_ids: inboxIds?.length ? inboxIds : undefined,
  period: period || undefined,
  from: from || undefined,
  to: to || undefined,
  max: max || undefined,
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

  // "Marcar como feito" (settled false takes it back).
  settle(id, settled = true) {
    return axios.post(`${this.url}/${id}/settle`, { settled });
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
