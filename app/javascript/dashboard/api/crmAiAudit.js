/* global axios */
import ApiClient from './ApiClient';

// Agente de IA > Auditoria da IA: settings, criteria, the report of a day,
// the evolution of the scores and the audit by hand of a period. Administrators only, except mySummary (the
// attendant's own summary, when the administrator shares it).
class CrmAiAuditAPI extends ApiClient {
  constructor() {
    super('crm/ai_audit', { accountScoped: true });
  }

  get criteriaUrl() {
    return `${this.baseUrl()}/crm/ai_audit_criteria`;
  }

  show() {
    return axios.get(this.url);
  }

  update(setting) {
    return axios.patch(this.url, { crm_ai_audit: setting });
  }

  // date: YYYY-MM-DD; without it, the latest day with reviews.
  report(date) {
    return axios.get(`${this.url}/report`, { params: date ? { date } : {} });
  }

  // days: 7, 30 or 90.
  evolution(days) {
    return axios.get(`${this.url}/evolution`, { params: { days } });
  }

  // check: only whether it is shared (for the menu).
  mySummary({ date, check } = {}) {
    const params = {};
    if (date) params.date = date;
    if (check) params.check = 1;
    return axios.get(`${this.url}/my_summary`, { params });
  }

  createCriterion(criterion) {
    return axios.post(this.criteriaUrl, { crm_ai_audit_criterion: criterion });
  }

  updateCriterion(id, criterion) {
    return axios.patch(`${this.criteriaUrl}/${id}`, {
      crm_ai_audit_criterion: criterion,
    });
  }

  deleteCriterion(id) {
    return axios.delete(`${this.criteriaUrl}/${id}`);
  }

  // The ratings, for Análise > Registro de atividades. { since, until, channel,
  // handled_by, handler_id, score, page }; { conversation_id, score } for the
  // ones of a conversation and its calls, of any day.
  reviews(params) {
    return axios.get(this.reviewsUrl, { params });
  }

  // One rating with its criteria. An attendant gets only their own, when shared.
  review(id) {
    return axios.get(`${this.reviewsUrl}/${id}`);
  }

  get reviewsUrl() {
    return `${this.baseUrl()}/crm/ai_audit_reviews`;
  }

  get conversationsUrl() {
    return `${this.baseUrl()}/crm/ai_audit_conversations`;
  }

  // Conversas: the conversations answered from a day on and their audit.
  // { since, until, state: none|marked|audited|all, page }
  conversations(params) {
    return axios.get(this.conversationsUrl, { params });
  }

  // What an audit by hand would rate and cost. { since, until, ids } or
  // { since, until, all: 1 } (every one without an audit).
  conversationsEstimate(params) {
    return axios.get(`${this.conversationsUrl}/estimate`, { params });
  }

  // Queues the audit in the background (same body as the estimate).
  auditConversations(body) {
    return axios.post(`${this.conversationsUrl}/audit`, body);
  }

  // { since, until, ids, marked }: marks (or unmarks) to rate again.
  markConversations(body) {
    return axios.post(`${this.conversationsUrl}/mark`, body);
  }
}

export default new CrmAiAuditAPI();
