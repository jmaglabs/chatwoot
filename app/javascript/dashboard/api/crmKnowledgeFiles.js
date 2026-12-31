/* global axios */
import ApiClient from './ApiClient';

// Files of the account knowledge base, next to the articles
// (crmKnowledgeItems). Administrators only.
class CrmKnowledgeFilesAPI extends ApiClient {
  constructor() {
    super('crm/knowledge_files', { accountScoped: true });
  }

  upload(file, subject = null) {
    const data = new FormData();
    data.append('file', file);
    if (subject) data.append('subject', subject);
    return axios.post(this.url, data);
  }

  // Separates the file into topics, or goes on after a failure.
  topics(id) {
    return axios.post(`${this.url}/${id}/topics`);
  }

  discardTopics(id) {
    return axios.delete(`${this.url}/${id}/topics`);
  }

  // The topics become articles and the file is erased.
  confirmTopics(id, { token, topics }) {
    return axios.post(`${this.url}/${id}/confirm_topics`, { token, topics });
  }

  // The original comes through this authenticated route (no public link).
  download(id) {
    return axios.get(`${this.url}/${id}/download`, { responseType: 'blob' });
  }
}

export default new CrmKnowledgeFilesAPI();
