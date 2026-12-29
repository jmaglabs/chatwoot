import { ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAlert } from 'dashboard/composables';
import { DEFAULT_MESSAGE } from 'dashboard/helper/paymentRequestSettings';
import Index from '../Index.vue';

vi.mock('dashboard/composables/useAccount');
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

withFullI18n('pt_BR');

const updateAccount = vi.fn();
const DEFAULTS = {
  button_label: null,
  message: null,
  pix_label: null,
  pix_enabled: true,
  boleto_label: null,
  boleto_enabled: true,
  link_label: null,
  link_enabled: true,
};

const mountPage = paymentRequest => {
  const currentAccount = ref({
    id: 1,
    settings: { payment_request: paymentRequest },
  });
  useAccount.mockReturnValue({ currentAccount, updateAccount });
  const wrapper = mount(Index, {
    global: {
      stubs: {
        BaseSettingsHeader: true,
        SettingsLayout: { template: '<div><slot name="body" /></div>' },
      },
    },
  });
  return { wrapper, currentAccount };
};

const el = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const input = (wrapper, name) =>
  wrapper.find(`input[data-testid="payment-${name}-label"]`);
const save = async wrapper => {
  await el(wrapper, 'payment-settings-save').trigger('click');
  await flushPromises();
};

describe('payment request settings', () => {
  beforeEach(() => vi.clearAllMocks());

  it('starts with the default texts, every button on and nothing to save', () => {
    const { wrapper } = mountPage();
    expect(wrapper.find('#payment-message').element.value).toBe(
      DEFAULT_MESSAGE
    );
    expect(
      ['pix', 'boleto', 'link'].map(method =>
        el(wrapper, `payment-${method}-switch`).attributes('aria-checked')
      )
    ).toEqual(['true', 'true', 'true']);
    expect(
      el(wrapper, 'payment-settings-save').attributes('disabled')
    ).toBeDefined();
  });

  it('saves the names, the text and the buttons, and previews them', async () => {
    updateAccount.mockResolvedValue();
    const { wrapper } = mountPage();
    await input(wrapper, 'button').setValue(' Cobrar cliente ');
    await input(wrapper, 'pix').setValue('Pagar com PIX');
    await el(wrapper, 'payment-boleto-switch').trigger('click');
    await wrapper
      .find('#payment-message')
      .setValue('Olá!\nCobrança de {descricao}, obrigado.');

    const preview = el(wrapper, 'payment-preview');
    expect(preview.text()).toContain('Pagar com PIX');
    expect(preview.find('[data-payment-message]').text()).toBe(
      'Olá!\nCobrança de Mensalidade de julho, obrigado.'
    );
    expect(preview.find('[data-payment-copy-boleto]').exists()).toBe(false);
    expect(el(wrapper, 'payment-boleto-label').exists()).toBe(false);

    await save(wrapper);
    expect(updateAccount).toHaveBeenCalledWith(
      {
        payment_request: {
          ...DEFAULTS,
          button_label: 'Cobrar cliente',
          message: 'Olá!\nCobrança de {descricao}, obrigado.',
          pix_label: 'Pagar com PIX',
          boleto_enabled: false,
        },
      },
      { silent: true }
    );
    expect(useAlert).toHaveBeenCalledWith('Configurações de pagamento salvas.');
  });

  it('does not save a text without the description', async () => {
    const { wrapper } = mountPage();
    await wrapper.find('#payment-message').setValue('Pague, por favor.');
    expect(el(wrapper, 'payment-message-error').text()).toContain(
      '{descricao}'
    );
    await save(wrapper);
    expect(updateAccount).not.toHaveBeenCalled();
  });

  it('goes back to the default text, saved as no choice', async () => {
    updateAccount.mockResolvedValue();
    const { wrapper } = mountPage({ message: 'Cobrança: {descricao}' });
    await el(wrapper, 'payment-message-reset').trigger('click');
    expect(el(wrapper, 'payment-message-reset').exists()).toBe(false);
    await save(wrapper);
    expect(updateAccount.mock.calls[0][0].payment_request).toEqual(DEFAULTS);
  });

  it('warns that the option disappears with every button off', async () => {
    const { wrapper } = mountPage({ pix_enabled: false, link_enabled: false });
    expect(el(wrapper, 'payment-all-off').exists()).toBe(false);
    await el(wrapper, 'payment-boleto-switch').trigger('click');
    expect(el(wrapper, 'payment-all-off').exists()).toBe(true);
  });

  it('keeps what was typed when another setting changes or saving fails', async () => {
    updateAccount.mockRejectedValue(new Error('offline'));
    const { wrapper, currentAccount } = mountPage();
    await input(wrapper, 'button').setValue('Cobrar');
    currentAccount.value = {
      id: 1,
      settings: { auto_resolve_after: 60 },
    };
    await flushPromises();
    await save(wrapper);
    expect(input(wrapper, 'button').element.value).toBe('Cobrar');
    expect(useAlert).toHaveBeenCalledWith(
      'Não foi possível salvar. Tente de novo.'
    );
  });
});
