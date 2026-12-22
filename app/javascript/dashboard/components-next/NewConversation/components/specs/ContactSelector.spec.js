import { mount } from '@vue/test-utils';
import ContactSelector from '../ContactSelector.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, { phoneNumber = '', country = '' } = {}) =>
      `${key.split('.').pop()} ${phoneNumber} ${country}`.trim(),
    locale: { value: 'pt_BR' },
  }),
}));

const maria = {
  id: 7,
  name: 'Maria',
  email: 'maria@example.com',
  phoneNumber: '+5521900000000',
};

const mountSelector = (props = {}) =>
  mount(ContactSelector, {
    props: {
      contacts: [],
      showContactsDropdown: true,
      isLoading: false,
      isCreatingContact: false,
      showInboxesDropdown: false,
      ...props,
    },
    global: { stubs: { Avatar: true } },
  });

const typeText = (wrapper, value) => wrapper.find('input').setValue(value);
const pressEnter = wrapper =>
  wrapper.find('input').trigger('keydown', { key: 'Enter' });
const options = wrapper =>
  wrapper.findAll('button').map(button => button.text());

describe('ContactSelector', () => {
  it('searches a phone by its digits and any other text as it is', async () => {
    const wrapper = mountSelector();

    await typeText(wrapper, '(21) 90000-0000');
    await typeText(wrapper, '(21) 90');
    await typeText(wrapper, 'Maria');

    expect(wrapper.emitted('searchContacts')).toEqual([
      ['5521900000000'],
      ['2190'],
      ['Maria'],
    ]);
  });

  it('offers a number that nobody has as a new contact', async () => {
    const wrapper = mountSelector();

    await typeText(wrapper, '(21) 90000-0000');
    expect(options(wrapper)).toEqual(['SEND_TO_NEW_NUMBER +55 21 90000-0000']);
    await wrapper.find('button').trigger('click');

    expect(wrapper.emitted('setSelectedContact')).toHaveLength(1);
    expect(wrapper.emitted('setSelectedContact')[0][0]).toMatchObject({
      action: 'create',
      value: '+5521900000000',
    });
  });

  it('creates with Enter, even before the search ends', async () => {
    const wrapper = mountSelector({ isLoading: true });

    await typeText(wrapper, '21900000000');
    expect(options(wrapper)).toEqual([]);
    await pressEnter(wrapper);

    expect(wrapper.emitted('setSelectedContact')).toEqual([
      [expect.objectContaining({ action: 'create', value: '+5521900000000' })],
    ]);
  });

  it('shows only the contact that already has the number', async () => {
    const wrapper = mountSelector({ contacts: [maria] });

    await typeText(wrapper, '+55 21 90000-0000');
    expect(options(wrapper)).toEqual(['Maria (+55 21 90000-0000)']);
    await wrapper.find('button').trigger('click');

    expect(wrapper.emitted('setSelectedContact')).toEqual([
      [expect.objectContaining({ ...maria, action: 'contact' })],
    ]);
  });

  it('uses the contact saved without the ninth digit on Enter', async () => {
    const legacy = { id: 8, name: 'Ana', phoneNumber: '+552180000000' };
    const wrapper = mountSelector({ contacts: [legacy] });

    await typeText(wrapper, '(21) 98000-0000');
    await pressEnter(wrapper);

    expect(wrapper.emitted('setSelectedContact')).toEqual([
      [expect.objectContaining({ id: 8, action: 'contact' })],
    ]);
  });

  it('offers both countries when the number has no "+" and exists in both', async () => {
    const wrapper = mountSelector();

    await typeText(wrapper, '34912345678');
    expect(options(wrapper)).toEqual([
      'SEND_TO_NEW_NUMBER_OF_COUNTRY +55 34 91234-5678 Brasil',
      'SEND_TO_NEW_NUMBER_OF_COUNTRY +34 912 34 56 78 Espanha',
    ]);
    await wrapper.findAll('button')[1].trigger('click');

    expect(wrapper.emitted('setSelectedContact')[0][0]).toMatchObject({
      action: 'create',
      value: '+34912345678',
    });
  });

  it('creates a number of another country without the "+" only from the menu', async () => {
    const wrapper = mountSelector();

    await typeText(wrapper, '351912345678');
    await pressEnter(wrapper);

    expect(wrapper.find('[role="status"]').exists()).toBe(false);
    expect(options(wrapper)).toEqual([
      'SEND_TO_NEW_NUMBER_OF_COUNTRY +351 912 345 678 Portugal',
    ]);
    expect(wrapper.emitted('setSelectedContact')).toBeUndefined();
  });

  it('puts back what was typed when creating the contact fails', async () => {
    const wrapper = mountSelector();
    await typeText(wrapper, '(21) 90000-0000');
    await pressEnter(wrapper);

    await wrapper.setProps({ isCreatingContact: true });
    expect(wrapper.find('input').exists()).toBe(false);
    await wrapper.setProps({ isCreatingContact: false });

    expect(wrapper.find('input').element.value).toBe('(21) 90000-0000');
    expect(options(wrapper)).toEqual(['SEND_TO_NEW_NUMBER +55 21 90000-0000']);
    expect(wrapper.emitted('searchContacts')).toHaveLength(2);
  });

  it('starts empty again after the contact is created and removed', async () => {
    const wrapper = mountSelector();
    await typeText(wrapper, '(21) 90000-0000');
    await pressEnter(wrapper);
    await wrapper.setProps({ isCreatingContact: true });
    await wrapper.setProps({
      isCreatingContact: false,
      selectedContact: maria,
    });
    await wrapper.setProps({ selectedContact: null });

    expect(wrapper.find('input').element.value).toBe('');
    expect(wrapper.emitted('searchContacts')).toHaveLength(1);
  });

  it('explains an incomplete number and creates nothing', async () => {
    const wrapper = mountSelector();

    await typeText(wrapper, '(21) 90000-00');
    await pressEnter(wrapper);

    expect(wrapper.find('[role="status"]').text()).toBe('INCOMPLETE_NUMBER');
    expect(options(wrapper)).toEqual([]);
    expect(wrapper.emitted('setSelectedContact')).toBeUndefined();
  });

  it('still creates a contact from a new e-mail', async () => {
    const wrapper = mountSelector();

    await typeText(wrapper, 'new@example.com');
    expect(options(wrapper)).toEqual(['new@example.com']);
    await wrapper.find('button').trigger('click');
    await vi.waitFor(() =>
      expect(wrapper.emitted('setSelectedContact')).toBeTruthy()
    );

    expect(wrapper.emitted('setSelectedContact')[0][0]).toMatchObject({
      action: 'create',
      value: 'new@example.com',
    });
  });

  it('shows the number once when it is also the name', () => {
    const wrapper = mountSelector({
      selectedContact: {
        id: 9,
        name: '+5521900000000',
        phoneNumber: '+5521900000000',
      },
    });

    expect(wrapper.text()).toContain('+55 21 90000-0000');
    expect(wrapper.text()).not.toContain('+5521900000000');
  });

  it('shows a long selected name whole, wrapping instead of cutting', () => {
    const longName = 'Maria Aparecida dos Santos Oliveira Pereira da Silva';
    const wrapper = mountSelector({
      selectedContact: { ...maria, name: longName },
    });

    const label = wrapper.find('[data-test-id="selected-contact-label"]');
    expect(label.text()).toContain(longName);
    expect(label.text()).toContain('maria@example.com');
    expect(label.classes()).not.toContain('truncate');
    expect(label.classes()).toContain('[overflow-wrap:anywhere]');
  });
});
