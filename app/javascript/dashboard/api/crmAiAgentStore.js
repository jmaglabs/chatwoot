/* global axios */
import ApiClient from './ApiClient';

// The agent store: ready agents to hire and the interview that creates one.
// Hiring and creating spend no AI; the interview and each piece of work do.
class CrmAiAgentStoreAPI extends ApiClient {
  constructor() {
    super('crm/ai_agent_store', { accountScoped: true });
  }

  get() {
    return axios.get(this.url);
  }

  hire(key) {
    return axios.post(`${this.url}/hire`, { key });
  }

  interview(messages, provider) {
    return axios.post(`${this.url}/interview`, { messages, provider });
  }

  proposal(messages, provider) {
    return axios.post(`${this.url}/proposal`, { messages, provider });
  }

  createAgent(agent) {
    return axios.post(`${this.url}/create_agent`, agent);
  }

  // One piece of work asked to an agent of the account.
  ask(agentId, messages) {
    const url = this.url.replace(/ai_agent_store$/, 'ai_agents');
    return axios.post(`${url}/${agentId}/ask`, { messages });
  }
}

export default new CrmAiAgentStoreAPI();
