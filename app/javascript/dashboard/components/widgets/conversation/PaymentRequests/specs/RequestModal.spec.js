import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import PaymentRequestsAPI from 'dashboard/api/paymentRequests';
import RequestModal from '../RequestModal.vue';
import { buildPixCode } from './pixFixture';

const { alert, close } = vi.hoisted(() => ({ alert: vi.fn(), close: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/paymentRequests', () => ({
  default: { getStatus: vi.fn(), send: vi.fn() },
}));

withFullI18n('pt_BR');

const DialogStub = {
  name: 'Dialog',
  props: ['title', 'showConfirmButton', 'disableConfirmButton'],
  emits: ['confirm'],
  methods: { open: vi.fn(), close },
  template:
    '<div><slot /><button v-if="showConfirmButton" data-test-id="confirm" :disabled="disableConfirmButton" @click="$emit(\'confirm\')">send</button></div>',
};

const mountModal = async (status = {}) => {
  PaymentRequestsAPI.getStatus.mockResolvedValue({
    data: {
      can_reply: true,
      delivery: 'text',
      blocked_reason: null,
      ...status,
    },
  });
  const wrapper = mount(RequestModal, {
    props: { conversationId: 12 },
    global: { stubs: { Dialog: DialogStub } },
  });
  wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

const field = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);
const confirm = async wrapper => {
  await field(wrapper, 'confirm').trigger('click');
  await flushPromises();
};

describe('PaymentRequests RequestModal', () => {
  beforeEach(() => {
    vi.clearAllMocks();
  });

  it('shows only the manual form, with no tabs and no native billing', async () => {
    const wrapper = await mountModal();
    expect(wrapper.find('[role="tablist"]').exists()).toBe(false);
    expect(wrapper.text()).not.toContain('Cobrança existente');
    expect(wrapper.text()).not.toContain('em breve');
    expect(wrapper.text()).toContain(
      'O pagamento não é confirmado automaticamente. Confira o recebimento no seu sistema de cobrança.'
    );
    expect(field(wrapper, 'payment-amount').exists()).toBe(true);
  });

  it('sends the filled form and closes', async () => {
    PaymentRequestsAPI.send.mockResolvedValue({ data: { id: 1 } });
    const wrapper = await mountModal();

    await field(wrapper, 'payment-amount').setValue('1.234,56');
    await field(wrapper, 'payment-description').setValue('Mensalidade');
    await field(wrapper, 'payment-link').setValue('https://pagar.exemplo.com');
    await confirm(wrapper);

    expect(PaymentRequestsAPI.getStatus).toHaveBeenCalledWith(12);
    expect(PaymentRequestsAPI.send).toHaveBeenCalledWith(12, {
      amount_cents: 123456,
      description: 'Mensalidade',
      payment_link: 'https://pagar.exemplo.com',
    });
    expect(alert).toHaveBeenCalledWith('Solicitação de pagamento enviada.');
    expect(close).toHaveBeenCalled();
  });

  it('shows the errors in pt-BR and does not send', async () => {
    const wrapper = await mountModal();
    await field(wrapper, 'payment-amount').setValue('0');
    await field(wrapper, 'payment-link').setValue('http://pagar.exemplo.com');
    await confirm(wrapper);

    expect(PaymentRequestsAPI.send).not.toHaveBeenCalled();
    const text = wrapper.text();
    expect(text).toContain('Informe um valor maior que zero.');
    expect(text).toContain('Informe a descrição do que está sendo cobrado.');
    expect(text).toContain('O link de pagamento precisa começar com https://.');
  });

  it('requires at least one payment method', async () => {
    const wrapper = await mountModal();
    await field(wrapper, 'payment-amount').setValue('10');
    await field(wrapper, 'payment-description').setValue('Taxa');
    await confirm(wrapper);

    expect(PaymentRequestsAPI.send).not.toHaveBeenCalled();
    expect(field(wrapper, 'payment-methods-error').text()).toContain(
      'Informe ao menos um meio de pagamento'
    );
  });

  it('asks for the PIX key of a dynamic code on WhatsApp Cloud', async () => {
    PaymentRequestsAPI.send.mockResolvedValue({ data: { id: 1 } });
    const pixCode = buildPixCode({ url: 'pix.exemplo.com/qr/v2/abc' });
    const wrapper = await mountModal({ delivery: 'whatsapp_cloud' });
    expect(field(wrapper, 'payment-pix-key').exists()).toBe(false);

    await field(wrapper, 'payment-amount').setValue('10');
    await field(wrapper, 'payment-description').setValue('Taxa');
    await field(wrapper, 'payment-pix').setValue(pixCode);
    expect(field(wrapper, 'payment-pix-key').exists()).toBe(true);
    await confirm(wrapper);
    expect(PaymentRequestsAPI.send).not.toHaveBeenCalled();
    expect(wrapper.text()).toContain('Este código PIX não traz a chave.');

    await field(wrapper, 'payment-pix-key').setValue('12.345.678/0001-95');
    await confirm(wrapper);
    expect(PaymentRequestsAPI.send).toHaveBeenCalledWith(12, {
      amount_cents: 1000,
      description: 'Taxa',
      pix_code: pixCode,
      pix_key: '12345678000195',
    });
  });

  it('offers only the methods the account keeps on', async () => {
    const wrapper = await mountModal({
      methods: ['pix', 'link'],
      button_label: 'Cobrar cliente',
    });
    expect(field(wrapper, 'payment-pix').exists()).toBe(true);
    expect(field(wrapper, 'payment-link').exists()).toBe(true);
    expect(field(wrapper, 'payment-boleto').exists()).toBe(false);
    expect(wrapper.findComponent(DialogStub).props('title')).toBe(
      'Cobrar cliente'
    );

    await confirm(wrapper);
    expect(field(wrapper, 'payment-methods-error').text()).toBe(
      'Informe ao menos um meio de pagamento: PIX ou link.'
    );
  });

  it('blocks sending when the account turned every method off', async () => {
    const wrapper = await mountModal({ methods: [] });
    expect(field(wrapper, 'payment-blocked').text()).toContain('desligados');
    expect(field(wrapper, 'confirm').attributes('disabled')).toBeDefined();
  });

  it('blocks sending outside the 24-hour window', async () => {
    const wrapper = await mountModal({ can_reply: false });
    expect(field(wrapper, 'payment-outside-window').text()).toContain(
      'Janela de 24 horas fechada'
    );
    expect(field(wrapper, 'confirm').exists()).toBe(false);
    expect(field(wrapper, 'payment-amount').exists()).toBe(false);
  });

  it('blocks sending when the inbox sending brakes apply', async () => {
    const wrapper = await mountModal({ blocked_reason: 'outside_hours' });
    expect(field(wrapper, 'payment-blocked').text()).toContain(
      'Fora do horário de envio'
    );
    expect(field(wrapper, 'confirm').attributes('disabled')).toBeDefined();
  });

  it('shows the backend error', async () => {
    PaymentRequestsAPI.send.mockRejectedValue({
      response: { data: { error: 'A janela de 24 horas está fechada.' } },
    });
    const wrapper = await mountModal();
    await field(wrapper, 'payment-amount').setValue('10');
    await field(wrapper, 'payment-description').setValue('Taxa');
    await field(wrapper, 'payment-link').setValue('https://pagar.exemplo.com');
    await confirm(wrapper);

    expect(alert).toHaveBeenCalledWith('A janela de 24 horas está fechada.');
    expect(close).not.toHaveBeenCalled();
  });
});
