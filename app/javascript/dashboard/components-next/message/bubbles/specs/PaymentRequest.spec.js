import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import PaymentRequest from '../PaymentRequest.vue';
import { provideMessageContext } from '../../provider.js';

const { alert, copy } = vi.hoisted(() => ({ alert: vi.fn(), copy: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('shared/helpers/clipboard', () => ({ copyTextToClipboard: copy }));

withFullI18n('pt_BR');

const mountBubble = paymentRequest => {
  const TestHost = defineComponent({
    components: { PaymentRequest },
    setup() {
      provideMessageContext({
        content: ref('Solicitação de pagamento'),
        contentAttributes: ref({ paymentRequest }),
      });
    },
    template: '<PaymentRequest />',
  });
  return mount(TestHost, {
    global: { stubs: { BaseBubble: { template: '<div><slot /></div>' } } },
  });
};

describe('PaymentRequest bubble', () => {
  beforeEach(() => vi.clearAllMocks());

  it('shows amount, description, due date and every method', async () => {
    copy.mockResolvedValue();
    const wrapper = mountBubble({
      amountCents: 60000,
      description: 'Mensalidade de julho',
      dueDate: '2026-12-20',
      pixCode: '000201pix',
      boletoLine: '1234',
      paymentLink: 'https://pagar.exemplo.com/abc',
      via: 'interactive',
      requestedBy: { name: 'Agente' },
    });

    expect(wrapper.text()).toContain('Solicitação de pagamento');
    expect(wrapper.find('[data-payment-amount]').text()).toBe('R$ 600,00');
    expect(wrapper.find('[data-payment-description]').text()).toBe(
      'Mensalidade de julho'
    );
    expect(wrapper.find('[data-payment-due-date]').text()).toContain(
      '20/12/2026'
    );
    expect(wrapper.text()).toContain('por Agente');
    expect(wrapper.text()).toContain('refere-se à: Mensalidade de julho');
    expect(wrapper.text()).toContain('Caso necessite de suporte');

    await wrapper.find('[data-payment-copy-pix]').trigger('click');
    expect(copy).toHaveBeenCalledWith('000201pix');
    await wrapper.find('[data-payment-copy-boleto]').trigger('click');
    expect(copy).toHaveBeenCalledWith('1234');

    const link = wrapper.find('[data-payment-open-link]');
    expect(link.attributes('href')).toBe('https://pagar.exemplo.com/abc');
    expect(link.attributes('rel')).toBe('noopener noreferrer');
  });

  it('shows the texts the message was sent with', () => {
    const wrapper = mountBubble({
      amountCents: 1000,
      description: 'Taxa',
      messageTemplate: 'Cobrança de {descricao}.\nObrigado!',
      labels: { pix: 'Pagar com PIX' },
      pixCode: '000201pix',
      boletoLine: '1234',
      via: 'text',
    });
    expect(wrapper.find('[data-payment-message]').text()).toBe(
      'Cobrança de Taxa.\nObrigado!'
    );
    expect(wrapper.text()).not.toContain('Caso necessite de suporte');
    expect(wrapper.find('[data-payment-copy-pix]').text()).toBe(
      'Pagar com PIX'
    );
    expect(wrapper.find('[data-payment-copy-boleto]').text()).toBe('Boleto');
  });

  it('hides missing methods and never links non-https values', () => {
    const wrapper = mountBubble({
      amountCents: 1000,
      description: 'Taxa',
      paymentLink: ['javascript', 'alert(1)'].join(':'),
      via: 'text',
    });
    expect(wrapper.find('[data-payment-copy-pix]').exists()).toBe(false);
    expect(wrapper.find('[data-payment-copy-boleto]').exists()).toBe(false);
    expect(wrapper.find('[data-payment-open-link]').exists()).toBe(false);
    expect(wrapper.find('[data-payment-due-date]').exists()).toBe(false);
    expect(wrapper.text()).toContain('Enviada como texto');
  });
});
