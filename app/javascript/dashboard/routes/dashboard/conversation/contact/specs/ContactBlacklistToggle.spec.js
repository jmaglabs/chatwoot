import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import ContactBlacklistToggle from '../ContactBlacklistToggle.vue';
import ContactBlacklistAPI from 'dashboard/api/contactBlacklist';

const { alert } = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: alert }));
vi.mock('dashboard/api/contactBlacklist', () => ({
  default: { getContact: vi.fn(), addContact: vi.fn(), removeContact: vi.fn() },
}));
vi.mock('dashboard/api/contacts', () => ({ default: { search: vi.fn() } }));

withFullI18n('pt_BR');

const free = {
  blacklisted: false,
  reason: null,
  created_at: null,
  created_by: null,
  same_person_as: null,
  can_remove: false,
};
const listed = {
  ...free,
  blacklisted: true,
  reason: 'Pediu para sair',
  created_at: '2026-12-21T12:00:00Z',
  created_by: { id: 1, name: 'Ana Teste' },
};

const Dialog = {
  name: 'Dialog',
  props: ['title', 'description', 'confirmButtonLabel'],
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
    '<form v-if="isOpen" @submit.prevent="$emit(\'confirm\')">{{ title }}<slot /></form>',
};

// Each test uses another contact: what is known about one is kept in memory.
let contactId = 100;
const mountToggle = async status => {
  contactId += 1;
  if (status)
    ContactBlacklistAPI.getContact.mockResolvedValue({ data: status });
  const wrapper = mount(ContactBlacklistToggle, {
    props: { contactId },
    global: { stubs: { Dialog } },
  });
  await flushPromises();
  return wrapper;
};
const theSwitch = wrapper =>
  wrapper.get('[data-testid="contact-blacklist-switch"]');

describe('ContactBlacklistToggle', () => {
  beforeEach(() => vi.clearAllMocks());

  it('asks for confirmation and saves the optional reason', async () => {
    const wrapper = await mountToggle(free);
    await theSwitch(wrapper).trigger('click');

    expect(ContactBlacklistAPI.addContact).not.toHaveBeenCalled();
    expect(wrapper.get('form').text()).toContain('Nada será enviado');

    ContactBlacklistAPI.addContact.mockResolvedValue({ data: listed });
    await wrapper.get('textarea').setValue('  Pediu para sair ');
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(ContactBlacklistAPI.addContact).toHaveBeenCalledWith(
      contactId,
      'Pediu para sair'
    );
    expect(theSwitch(wrapper).attributes('aria-checked')).toBe('true');
    expect(wrapper.text()).toContain('Colocado por Ana Teste em 21/12/2026.');
    expect(wrapper.text()).toContain('Motivo: Pediu para sair');
    expect(wrapper.find('form').exists()).toBe(false);
  });

  it('keeps the dialog open when it could not be saved', async () => {
    const wrapper = await mountToggle(free);
    await theSwitch(wrapper).trigger('click');
    ContactBlacklistAPI.addContact.mockRejectedValue(new Error('offline'));
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(wrapper.find('form').exists()).toBe(true);
    expect(theSwitch(wrapper).attributes('aria-checked')).toBe('false');
    expect(alert).toHaveBeenCalledWith(
      'Não foi possível colocar na blacklist. Tente de novo.'
    );
  });

  it('locks the switch for who cannot take the contact out', async () => {
    const wrapper = await mountToggle(listed);

    expect(theSwitch(wrapper).attributes('disabled')).toBeDefined();
    expect(
      wrapper.get('[data-testid="contact-blacklist-admin-only"]').text()
    ).toBe('Só administradores podem tirar da blacklist.');
  });

  it('lets an administrator take the contact out, after confirming', async () => {
    const wrapper = await mountToggle({ ...listed, can_remove: true });
    await theSwitch(wrapper).trigger('click');
    expect(ContactBlacklistAPI.removeContact).not.toHaveBeenCalled();

    ContactBlacklistAPI.removeContact.mockResolvedValue({ data: free });
    await wrapper.get('form').trigger('submit');
    await flushPromises();

    expect(ContactBlacklistAPI.removeContact).toHaveBeenCalledWith(contactId);
    expect(theSwitch(wrapper).attributes('aria-checked')).toBe('false');
  });

  it('says when the block comes from another contact of the same person', async () => {
    const wrapper = await mountToggle({
      ...listed,
      same_person_as: { id: 9, name: 'Ana Antiga' },
    });

    expect(
      wrapper.get('[data-testid="contact-blacklist-same-person"]').text()
    ).toContain('Ana Antiga');
  });

  it('explains the difference between the three marks', async () => {
    const wrapper = await mountToggle(free);
    await wrapper
      .get('[data-testid="contact-blacklist-help-toggle"]')
      .trigger('click');
    const help = wrapper.get('[data-testid="contact-blacklist-help"]').text();

    ['Blacklist:', 'Não enviar mensagens automáticas:', 'Bloquear:'].forEach(
      name => expect(help).toContain(name)
    );
  });

  it('does not let anyone change what could not be checked', async () => {
    ContactBlacklistAPI.getContact.mockRejectedValue(new Error('offline'));
    const wrapper = await mountToggle();

    expect(wrapper.get('[data-testid="contact-blacklist-error"]').text()).toBe(
      'Não foi possível conferir a blacklist.'
    );
    expect(theSwitch(wrapper).attributes('disabled')).toBeDefined();
  });
});
