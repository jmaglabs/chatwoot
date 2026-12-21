import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import LgpdAPI from 'dashboard/api/lgpd';
import AnonymizeContactDialog from '../AnonymizeContactDialog.vue';

// Real pt-BR messages: also proves every text of the dialog exists.
withFullI18n('pt_BR');

const { alert, dispatch } = vi.hoisted(() => ({
  alert: vi.fn(),
  dispatch: vi.fn(),
}));
vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
}));
vi.mock('dashboard/api/lgpd', () => ({
  default: { getContactAnonymization: vi.fn(), anonymizeContact: vi.fn() },
}));

const close = vi.fn();
const DialogStub = {
  props: ['disableConfirmButton', 'showConfirmButton', 'isLoading'],
  emits: ['confirm', 'close'],
  methods: { open() {}, close },
  template:
    '<section><slot /><button class="confirm" :disabled="disableConfirmButton" @click="$emit(\'confirm\')" /></section>',
};

const preview = (overrides = {}) => ({
  anonymization: null,
  contact_name: 'Ana Teste',
  preview: {
    open_conversations: 0,
    conversations: 2,
    messages: 1,
    attachments: 0,
    ...overrides,
  },
});

const mountDialog = async () => {
  const wrapper = mount(AnonymizeContactDialog, {
    props: { contactId: 12 },
    global: { stubs: { Dialog: DialogStub, Spinner: true } },
  });
  wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

const byTestId = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);
const fill = async (wrapper, reason, name) => {
  await wrapper.get('textarea').setValue(reason);
  await wrapper.get('input').setValue(name);
};

describe('AnonymizeContactDialog', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.useRealTimers();
  });

  it('shows what changes, with the counts in pt-BR', async () => {
    LgpdAPI.getContactAnonymization.mockResolvedValue({ data: preview() });
    const wrapper = await mountDialog();

    const chips = byTestId(wrapper, 'lgpd-anonymize-preview')
      .findAll('li')
      .map(item => item.text());
    expect(chips).toEqual(['2 conversas', '1 mensagem']);
    expect(wrapper.text()).toContain(
      'Para confirmar, digite o nome do contato: Ana Teste'
    );
    expect(wrapper.text()).toContain('Twilio');
  });

  it('only allows the confirmation with a reason and the exact name', async () => {
    LgpdAPI.getContactAnonymization.mockResolvedValue({ data: preview() });
    const wrapper = await mountDialog();
    const button = () => wrapper.get('button.confirm');

    expect(button().attributes('disabled')).toBeDefined();
    await fill(wrapper, 'Pedido do titular', 'Ana');
    expect(button().attributes('disabled')).toBeDefined();
    await fill(wrapper, '', '  ana   TESTE ');
    expect(button().attributes('disabled')).toBeDefined();
    await fill(wrapper, 'Pedido do titular', '  ana   TESTE ');
    expect(button().attributes('disabled')).toBeUndefined();
  });

  it('blocks while the contact has open conversations', async () => {
    LgpdAPI.getContactAnonymization.mockResolvedValue({
      data: preview({ open_conversations: 2 }),
    });
    const wrapper = await mountDialog();
    await fill(wrapper, 'Pedido', 'Ana Teste');

    expect(byTestId(wrapper, 'lgpd-anonymize-open').text()).toBe(
      'Resolva antes as 2 conversas abertas deste contato.'
    );
    expect(wrapper.get('button.confirm').attributes('disabled')).toBeDefined();
  });

  it('sends, waits for the work and reloads the contact when done', async () => {
    vi.useFakeTimers();
    LgpdAPI.getContactAnonymization.mockResolvedValueOnce({ data: preview() });
    const wrapper = await mountDialog();
    await fill(wrapper, ' Pedido por e-mail ', 'Ana Teste');

    LgpdAPI.anonymizeContact.mockResolvedValue({
      data: { anonymization: { status: 'pending' }, contact_name: 'Ana Teste' },
    });
    await wrapper.get('button.confirm').trigger('click');
    await flushPromises();
    expect(LgpdAPI.anonymizeContact).toHaveBeenCalledWith(12, {
      reason: 'Pedido por e-mail',
      confirmation: 'Ana Teste',
    });
    expect(byTestId(wrapper, 'lgpd-anonymize-working').exists()).toBe(true);

    LgpdAPI.getContactAnonymization.mockResolvedValue({
      data: { anonymization: { status: 'done' }, contact_name: 'Contato' },
    });
    await vi.advanceTimersByTimeAsync(2000);
    await flushPromises();

    expect(close).toHaveBeenCalled();
    expect(alert).toHaveBeenCalledWith('Contato anonimizado.');
    expect(dispatch).toHaveBeenCalledWith('contacts/show', { id: 12 });
  });

  it('shows the server error in pt-BR and a generic one for unknown codes', async () => {
    LgpdAPI.getContactAnonymization.mockResolvedValue({ data: preview() });
    const wrapper = await mountDialog();
    await fill(wrapper, 'Pedido', 'Ana Teste');

    LgpdAPI.anonymizeContact.mockRejectedValueOnce({
      response: { data: { error: 'confirmation_mismatch' } },
    });
    await wrapper.get('button.confirm').trigger('click');
    await flushPromises();
    expect(byTestId(wrapper, 'lgpd-anonymize-error').text()).toBe(
      'O nome digitado não é igual ao nome do contato.'
    );

    LgpdAPI.anonymizeContact.mockRejectedValueOnce({
      response: { data: { error: 'something_else' } },
    });
    await wrapper.get('button.confirm').trigger('click');
    await flushPromises();
    expect(byTestId(wrapper, 'lgpd-anonymize-error').text()).toBe(
      'Não foi possível anonimizar. Tente de novo.'
    );
  });

  it('says when the contact was already anonymized', async () => {
    LgpdAPI.getContactAnonymization.mockResolvedValue({
      data: {
        anonymization: { status: 'done' },
        contact_name: 'Contato',
        preview: null,
      },
    });
    const wrapper = await mountDialog();
    expect(byTestId(wrapper, 'lgpd-anonymize-done').text()).toBe(
      'Este contato já foi anonimizado.'
    );
    expect(wrapper.find('textarea').exists()).toBe(false);
  });
});
