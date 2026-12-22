import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import SharedAttachmentsAPI from 'dashboard/api/sharedAttachments';
import ContactModal from '../ContactModal.vue';
import { dialogStub } from './dialogStub';

const { alert, close, search } = vi.hoisted(() => ({
  alert: vi.fn(),
  close: vi.fn(),
  search: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/sharedAttachments', () => ({
  default: { getStatus: vi.fn(), sendContacts: vi.fn() },
}));
vi.mock(
  'dashboard/components-next/NewConversation/helpers/composeConversationHelper',
  () => ({ createContactSearcher: () => search })
);

withFullI18n('pt_BR');

const MARIA = {
  id: 1,
  name: 'Maria Souza',
  phoneNumber: '+5511988887777',
  email: 'maria@example.com',
  additionalAttributes: { companyName: 'Padaria Exemplo' },
};
const JOAO = { id: 2, name: 'João', phoneNumber: '+5511977776666' };
const ANA = { id: 3, name: 'Ana', email: 'ana@example.com' };

const mountModal = async () => {
  const wrapper = mount(ContactModal, {
    props: { conversationId: 12 },
    global: { stubs: { Dialog: dialogStub(close), Avatar: true } },
  });
  wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

const field = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);
const results = wrapper => wrapper.findAll('[data-test-id="contact-result"]');
const previews = wrapper =>
  wrapper.findAll('[data-test-id="share-preview"]').map(card => card.text());
const find = async (wrapper, text, contacts) => {
  search.mockResolvedValue(contacts);
  await wrapper.get('input[data-test-id="contact-search"]').setValue(text);
  await vi.advanceTimersByTimeAsync(400);
  await flushPromises();
};
const confirm = async wrapper => {
  await field(wrapper, 'confirm').trigger('click');
  await flushPromises();
};

describe('ContactModal', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.useFakeTimers();
    SharedAttachmentsAPI.getStatus.mockResolvedValue({
      data: {
        can_reply: true,
        kinds: ['location', 'contact'],
        contact_extras: ['email', 'company'],
        blocked_reason: null,
      },
    });
    SharedAttachmentsAPI.sendContacts.mockResolvedValue({ data: {} });
  });
  afterEach(() => vi.useRealTimers());

  it('sends only name and phone unless the agent marks more', async () => {
    const wrapper = await mountModal();
    expect(field(wrapper, 'confirm').attributes('disabled')).toBeDefined();

    await find(wrapper, 'mar', [MARIA]);
    await results(wrapper)[0].trigger('click');
    expect(previews(wrapper)[0]).toContain('+5511988887777');
    expect(previews(wrapper)[0]).not.toContain('maria@example.com');
    expect(previews(wrapper)[0]).not.toContain('Padaria');

    await confirm(wrapper);
    expect(SharedAttachmentsAPI.sendContacts).toHaveBeenCalledWith(12, {
      contactIds: [1],
      includeEmail: false,
      includeCompany: false,
    });
    expect(alert).toHaveBeenCalledWith('Contato enviado.');
    expect(close).toHaveBeenCalled();
  });

  it('previews the email and the company once marked', async () => {
    const wrapper = await mountModal();
    await find(wrapper, 'mar', [MARIA]);
    await results(wrapper)[0].trigger('click');
    await wrapper.findAll('input[type="checkbox"]')[0].setValue(true);
    await wrapper.findAll('input[type="checkbox"]')[1].setValue(true);
    expect(previews(wrapper)[0]).toContain('maria@example.com');
    expect(previews(wrapper)[0]).toContain('Padaria Exemplo');

    await confirm(wrapper);
    expect(SharedAttachmentsAPI.sendContacts.mock.calls[0][1]).toEqual({
      contactIds: [1],
      includeEmail: true,
      includeCompany: true,
    });
  });

  it('does not offer the email and the company where the channel has no place for them', async () => {
    SharedAttachmentsAPI.getStatus.mockResolvedValue({
      data: {
        can_reply: true,
        kinds: ['location', 'contact'],
        contact_extras: [],
        blocked_reason: null,
      },
    });
    const wrapper = await mountModal();
    await find(wrapper, 'mar', [MARIA]);
    await results(wrapper)[0].trigger('click');
    expect(wrapper.findAll('input[type="checkbox"]')).toHaveLength(0);
  });

  it('keeps the chosen contacts between searches, in order', async () => {
    const wrapper = await mountModal();
    await find(wrapper, 'joão', [JOAO]);
    await results(wrapper)[0].trigger('click');
    await find(wrapper, 'mar', [MARIA]);
    await results(wrapper)[0].trigger('click');
    expect(wrapper.text()).toContain(
      'Cada contato vai em uma mensagem separada.'
    );

    await confirm(wrapper);
    expect(
      SharedAttachmentsAPI.sendContacts.mock.calls[0][1].contactIds
    ).toEqual([2, 1]);
    expect(alert).toHaveBeenCalledWith('2 contatos enviados.');
  });

  it('does not let a contact without phone be chosen', async () => {
    const wrapper = await mountModal();
    await find(wrapper, 'ana', [ANA]);
    expect(results(wrapper)[0].attributes('disabled')).toBeDefined();
    expect(results(wrapper)[0].text()).toContain(
      'Sem telefone, não dá para enviar'
    );
  });

  it('stops at ten contacts and lets one be removed', async () => {
    const wrapper = await mountModal();
    const many = Array.from({ length: 11 }, (_, index) => ({
      id: index + 1,
      name: `Contato ${index + 1}`,
      phoneNumber: `+55119888877${index + 10}`,
    }));
    await find(wrapper, 'contato', many);
    for (let index = 0; index < 10; index += 1)
      // eslint-disable-next-line no-await-in-loop
      await results(wrapper)[index].trigger('click');
    expect(results(wrapper)[10].attributes('disabled')).toBeDefined();
    expect(wrapper.text()).toContain('até 10 contatos por vez');

    await field(wrapper, 'contact-remove').trigger('click');
    expect(previews(wrapper)).toHaveLength(9);
    expect(results(wrapper)[10].attributes('disabled')).toBeUndefined();
  });

  it('tells when nothing is found and when the search fails', async () => {
    const wrapper = await mountModal();
    await find(wrapper, 'zzz', []);
    expect(field(wrapper, 'contact-search-message').text()).toBe(
      'Nenhum contato encontrado.'
    );

    search.mockRejectedValue(new Error('network'));
    await wrapper.get('input[data-test-id="contact-search"]').setValue('yyy');
    await vi.advanceTimersByTimeAsync(400);
    await flushPromises();
    expect(field(wrapper, 'contact-search-message').text()).toContain(
      'Não foi possível buscar'
    );
  });

  it('starts empty when opened again', async () => {
    const wrapper = await mountModal();
    await find(wrapper, 'mar', [MARIA]);
    await results(wrapper)[0].trigger('click');
    wrapper.vm.open();
    await flushPromises();
    expect(previews(wrapper)).toHaveLength(0);
    expect(results(wrapper)).toHaveLength(0);
  });
});
