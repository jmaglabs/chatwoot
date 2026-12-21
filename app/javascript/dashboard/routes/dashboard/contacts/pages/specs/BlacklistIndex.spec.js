import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import BlacklistIndex from '../BlacklistIndex.vue';
import ContactBlacklistAPI from 'dashboard/api/contactBlacklist';
import ContactAPI from 'dashboard/api/contacts';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { accountId: 2 } }),
  useRouter: () => ({ push: vi.fn() }),
}));
vi.mock('dashboard/api/contacts', () => ({ default: { search: vi.fn() } }));
vi.mock('dashboard/api/contactBlacklist', () => ({
  default: { list: vi.fn(), delete: vi.fn(), addContact: vi.fn() },
}));

withFullI18n('pt_BR');

const entry = (overrides = {}) => ({
  id: 1,
  reason: 'Pediu para sair',
  created_at: '2026-12-21T12:00:00Z',
  created_by_name: 'Ana Teste',
  contact: {
    id: 9,
    name: 'Contato Fictício',
    email: 'ficticio@example.com',
    phone_number: '+5500900000000',
    thumbnail: '',
  },
  ...overrides,
});

const answer = (payload, meta = {}) =>
  ContactBlacklistAPI.list.mockResolvedValue({
    data: {
      payload,
      meta: {
        count: payload.length,
        per_page: 25,
        can_remove: true,
        ...meta,
      },
    },
  });

const Dialog = {
  name: 'Dialog',
  props: ['title', 'description', 'disableConfirmButton'],
  emits: ['confirm'],
  data: () => ({ isOpen: false }),
  methods: {
    open() {
      this.isOpen = true;
    },
    close() {
      this.isOpen = false;
    },
  },
  template:
    '<form v-if="isOpen" @submit.prevent="$emit(\'confirm\')">{{ title }} {{ description }}<slot /></form>',
};

const mountPage = async () => {
  const wrapper = mount(BlacklistIndex, {
    global: {
      stubs: {
        Dialog,
        Avatar: true,
        PaginationFooter: true,
        RouterLink: {
          name: 'RouterLink',
          props: ['to'],
          template: '<a><slot /></a>',
        },
      },
      directives: { tooltip: {} },
    },
  });
  await flushPromises();
  return wrapper;
};

describe('BlacklistIndex', () => {
  beforeEach(() => vi.clearAllMocks());
  afterEach(() => vi.useRealTimers());

  it('lists who, why and by whom, with a link to the contact', async () => {
    answer([entry()]);
    const wrapper = await mountPage();
    const text = wrapper.get('table').text();

    [
      'Contato Fictício',
      '+5500900000000 · ficticio@example.com',
      'Pediu para sair',
      'Ana Teste',
    ].forEach(part => expect(text).toContain(part));
    expect(
      wrapper.findComponent({ name: 'RouterLink' }).props('to')
    ).toMatchObject({ name: 'contacts_edit', params: { contactId: 9 } });
  });

  it('keeps showing a person whose contact was deleted', async () => {
    answer([entry({ contact: null, reason: null, created_by_name: null })]);
    const text = (await mountPage()).get('table').text();

    expect(text).toContain('Contato apagado');
    expect(text).toContain('Sem motivo');
  });

  it('takes a person out after confirming and reloads the list', async () => {
    answer([entry()]);
    ContactBlacklistAPI.delete.mockResolvedValue({});
    const wrapper = await mountPage();
    await wrapper.get('[data-testid="blacklist-remove"]').trigger('click');
    expect(ContactBlacklistAPI.delete).not.toHaveBeenCalled();

    answer([]);
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(ContactBlacklistAPI.delete).toHaveBeenCalledWith(1);
    expect(wrapper.text()).toContain('Ninguém na blacklist.');
  });

  it('has no button to take out for who is not an administrator', async () => {
    answer([entry()], { can_remove: false });
    const wrapper = await mountPage();

    expect(wrapper.find('[data-testid="blacklist-remove"]').exists()).toBe(
      false
    );
  });

  it('searches in the server', async () => {
    answer([entry()]);
    const wrapper = await mountPage();
    vi.useFakeTimers();
    answer([]);
    await wrapper.get('input[type="search"]').setValue(' ana ');
    vi.advanceTimersByTime(400);
    vi.useRealTimers();
    await flushPromises();

    expect(ContactBlacklistAPI.list).toHaveBeenLastCalledWith({
      page: 1,
      q: 'ana',
    });
    expect(wrapper.text()).toContain('Ninguém encontrado com essa busca.');
  });

  it('shows an error with a way to try again', async () => {
    ContactBlacklistAPI.list.mockRejectedValue(new Error('offline'));
    const wrapper = await mountPage();

    expect(wrapper.text()).toContain('Não foi possível carregar a blacklist.');
  });

  it('adds a contact found by the search', async () => {
    answer([]);
    ContactAPI.search.mockResolvedValue({
      data: { payload: [{ id: 9, name: 'Contato Fictício', email: null }] },
    });
    ContactBlacklistAPI.addContact.mockResolvedValue({
      data: { blacklisted: true },
    });
    const wrapper = await mountPage();
    await wrapper.get('[data-testid="blacklist-add"]').trigger('click');
    const dialog = wrapper.getComponent({ name: 'Dialog' });
    expect(dialog.props('disableConfirmButton')).toBe(true);

    await wrapper.get('form input[type="search"]').setValue('fict');
    await vi.waitFor(() => expect(ContactAPI.search).toHaveBeenCalled());
    await flushPromises();
    await wrapper
      .get('[data-testid="blacklist-contact-option"]')
      .trigger('click');
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(ContactBlacklistAPI.addContact).toHaveBeenCalledWith(9, '');
    expect(ContactBlacklistAPI.list).toHaveBeenCalledTimes(2);
  });
});
