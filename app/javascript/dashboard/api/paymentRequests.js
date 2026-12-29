/* global axios */
import ApiClient from './ApiClient';

// "Solicitar pagamento" (manual) in a conversation.
class PaymentRequestsAPI extends ApiClient {
  constructor() {
    super('conversations', { accountScoped: true });
  }

  conversationUrl(conversationId) {
    return `${this.url}/${conversationId}/payment_request`;
  }

  // { can_reply, delivery: 'whatsapp_cloud' | 'text', blocked_reason,
  //   methods: ['pix', 'boleto', 'link'], button_label }
  getStatus(conversationId) {
    return axios.get(this.conversationUrl(conversationId));
  }

  send(conversationId, payload) {
    return axios.post(this.conversationUrl(conversationId), payload);
  }
}

export default new PaymentRequestsAPI();
