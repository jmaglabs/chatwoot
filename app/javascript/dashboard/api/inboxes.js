/* global axios */
import CacheEnabledApiClient from './CacheEnabledApiClient';

class Inboxes extends CacheEnabledApiClient {
  constructor() {
    super('inboxes', { accountScoped: true });
  }

  // eslint-disable-next-line class-methods-use-this
  get cacheModelName() {
    return 'inbox';
  }

  getCampaigns(inboxId) {
    return axios.get(`${this.url}/${inboxId}/campaigns`);
  }

  deleteInboxAvatar(inboxId) {
    return axios.delete(`${this.url}/${inboxId}/avatar`);
  }

  getAgentBot(inboxId) {
    return axios.get(`${this.url}/${inboxId}/agent_bot`);
  }

  setAgentBot(inboxId, botId) {
    return axios.post(`${this.url}/${inboxId}/set_agent_bot`, {
      agent_bot: botId,
    });
  }

  // "None" in the automation tab: agents and bots leave this inbox only.
  turnOffAutomation(inboxId) {
    return axios.delete(`${this.url}/${inboxId}/automation`);
  }

  // AI agents that answer in the inbox and its reply limit: administrators only.
  getAiAgents(inboxId) {
    return axios.get(`${this.url}/${inboxId}/ai_agents`);
  }

  // answered_by ({ type: "agent" or "router", id }, null for nobody) and
  // reply_limit and typing_indicator (true or false): only what changes.
  updateAiAgents(inboxId, changes) {
    return axios.patch(`${this.url}/${inboxId}/ai_agents`, changes);
  }

  // Chatbots that answer in the inbox: administrators only.
  getChatbots(inboxId) {
    return axios.get(`${this.url}/${inboxId}/chatbots`);
  }

  // chatbotIds takes the place of the chatbots linked before ([] for none).
  updateChatbots(inboxId, chatbotIds) {
    return axios.patch(`${this.url}/${inboxId}/chatbots`, {
      chatbot_ids: chatbotIds,
    });
  }

  // Greeting, ready questions and fixed menu of a Facebook page on Messenger: administrators only.
  getMessengerProfile(inboxId) {
    return axios.get(`${this.url}/${inboxId}/messenger_profile`);
  }

  updateMessengerProfile(inboxId, profile) {
    return axios.patch(`${this.url}/${inboxId}/messenger_profile`, {
      messenger_profile: profile,
    });
  }

  // One WhatsApp secret (webhook_verify_token, api_key or app_secret), fetched on demand: administrators only.
  getWhatsappSecret(inboxId, field) {
    return axios.get(`${this.url}/${inboxId}/whatsapp_secret`, {
      params: { field },
    });
  }

  syncTemplates(inboxId) {
    return axios.post(`${this.url}/${inboxId}/sync_templates`);
  }

  getMessageTemplates(inboxId, params = {}, config = {}) {
    return axios.get(`${this.url}/${inboxId}/message_templates`, {
      ...config,
      params,
    });
  }

  updateWhatsappBusinessManagementToken(inboxId, businessManagementToken) {
    return axios.put(
      `${this.url}/${inboxId}/whatsapp_business_management_token`,
      {
        business_management_token: businessManagementToken,
      }
    );
  }

  createCSATTemplate(inboxId, template) {
    return axios.post(`${this.url}/${inboxId}/csat_template`, {
      template,
    });
  }

  getCSATTemplateStatus(inboxId) {
    return axios.get(`${this.url}/${inboxId}/csat_template`);
  }

  analyzeCSATTemplateUtility(inboxId, template) {
    return axios.post(`${this.url}/${inboxId}/csat_template/analyze`, {
      template,
    });
  }

  resetSecret(inboxId) {
    return axios.post(`${this.url}/${inboxId}/reset_secret`);
  }

  rotateHmacToken(inboxId) {
    return axios.post(`${this.url}/${inboxId}/rotate_hmac_token`);
  }
}

export default new Inboxes();
