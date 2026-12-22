import { computed, ref } from 'vue';
import { shallowMount } from '@vue/test-utils';
import Message from '../Message.vue';
import PaymentRequestBubble from '../bubbles/PaymentRequest.vue';
import { MESSAGE_TYPES } from '../constants';

vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: () => true }),
}));

vi.mock('dashboard/composables', () => ({ useTrack: vi.fn() }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ref(() => ({})),
}));
vi.mock('vue-router', () => ({ useRoute: () => ({ params: {}, query: {} }) }));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('shared/composables/useBranding', () => ({
  useBranding: () => ({ replaceInstallationName: text => text }),
}));
vi.mock('dashboard/composables/useTranslations', () => ({
  useTranslations: () => ({ translationContent: computed(() => '') }),
}));

const paymentRequest = { amountCents: 1000, description: 'Pedido fictício' };

const mountMessage = props =>
  shallowMount(Message, {
    props: {
      id: 1,
      status: 'sent',
      conversationId: 1,
      createdAt: 1,
      currentUserId: 1,
      content: 'Solicitação de pagamento',
      contentAttributes: { paymentRequest },
      ...props,
    },
  });

describe('Message with payment request', () => {
  it('renders the payment card for outgoing messages', () => {
    const wrapper = mountMessage({ messageType: MESSAGE_TYPES.OUTGOING });
    expect(wrapper.findComponent(PaymentRequestBubble).exists()).toBe(true);
  });

  it('does not render the payment card for incoming messages', () => {
    const wrapper = mountMessage({ messageType: MESSAGE_TYPES.INCOMING });
    expect(wrapper.findComponent(PaymentRequestBubble).exists()).toBe(false);
  });

  it('does not render the payment card for private notes', () => {
    const wrapper = mountMessage({
      messageType: MESSAGE_TYPES.OUTGOING,
      private: true,
    });
    expect(wrapper.findComponent(PaymentRequestBubble).exists()).toBe(false);
  });
});
