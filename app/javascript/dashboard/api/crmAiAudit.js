/* global axios */
import ApiClient from './ApiClient';

// Agente de IA > Auditoria da IA: settings, criteria, the report of a day and
// the evolution of the scores. Administrators only, except mySummary (the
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
}

export default new CrmAiAuditAPI();
