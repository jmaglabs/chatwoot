import { mount } from '@vue/test-utils';
import ContactSelector from '../ContactSelector.vue';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, { phoneNumber = '' } = {}) =>
      `${key.split('.').pop()} ${phoneNumber}`.trim(),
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
});
