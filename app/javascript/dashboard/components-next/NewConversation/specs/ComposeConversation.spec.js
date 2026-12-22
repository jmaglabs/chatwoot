import { flushPromises, shallowMount } from '@vue/test-utils';
import ContactAPI from 'dashboard/api/contacts';
import ComposeConversation from '../ComposeConversation.vue';
import ComposeNewConversationForm from '../components/ComposeNewConversationForm.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

const { dispatch, getterValues } = vi.hoisted(() => ({
  dispatch: vi.fn(),
  getterValues: {
    'contacts/getContactById': { value: id => ({ id: Number(id) }) },
    'inboxes/getInboxes': { value: [] },
    'globalConfig/get': { value: {} },
  },
}));

vi.mock('vue-router', () => ({
  useRoute: () => ({ params: { inbox_id: '12' } }),
}));

vi.mock('dashboard/api/contacts');

vi.mock('dashboard/composables/store', () => ({
  useStore: () => ({ dispatch }),
  useMapGetter: key => getterValues[key],
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ fetchSignatureFlagFromUISettings: vi.fn() }),
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

describe('ComposeConversation', () => {
  beforeEach(() => {
    dispatch.mockClear();
  });

  it('fetches the contactable inboxes of the contact when the popover opens', () => {
    const wrapper = shallowMount(ComposeConversation, {
      props: { contactId: '48213' },
    });

    wrapper.findComponent(Popover).vm.$emit('show');

    expect(dispatch).toHaveBeenCalledWith(
      'contacts/fetchContactableInbox',
      '48213'
    );
  });

  it('does not fetch contactable inboxes when no contact is preselected', () => {
    const wrapper = shallowMount(ComposeConversation);

    wrapper.findComponent(Popover).vm.$emit('show');

    expect(dispatch).toHaveBeenCalledWith('inboxes/get');
    expect(dispatch).not.toHaveBeenCalledWith(
      'contacts/fetchContactableInbox',
      expect.anything()
    );
  });

  describe('when a contact is picked in the form', () => {
    const contact = { id: 7, name: '+5521900000000' };
    const PopoverStub = { template: '<div><slot name="content" /></div>' };
    const mountForm = () =>
      shallowMount(ComposeConversation, {
        global: { stubs: { Popover: PopoverStub } },
      }).findComponent(ComposeNewConversationForm);

    beforeEach(() => {
      vi.clearAllMocks();
      ContactAPI.create.mockResolvedValue({ data: { payload: { contact } } });
      ContactAPI.getContactableInboxes.mockResolvedValue({
        data: { payload: [{ source_id: '1', inbox: { id: 12 } }] },
      });
    });

    it('creates a new number only once on a double click', async () => {
      const form = mountForm();
      const item = { action: 'create', value: '+5521900000000' };

      form.vm.$emit('updateSelectedContact', item);
      form.vm.$emit('updateSelectedContact', item);
      await flushPromises();

      expect(ContactAPI.create).toHaveBeenCalledTimes(1);
      expect(form.props('selectedContact')).toMatchObject({
        ...contact,
        contactInboxes: [{ id: 12, sourceId: '1' }],
      });
    });

    it('tells the form which inbox is on screen', () => {
      expect(mountForm().props('currentInboxId')).toBe(12);
    });

    it('is loading from the first key of a search', async () => {
      const form = mountForm();

      form.vm.$emit('searchContacts', '5521900000000');
      await flushPromises();

      expect(form.props('isLoading')).toBe(true);
      expect(ContactAPI.search).not.toHaveBeenCalled();
    });
  });

  it('is not there for a role that only reads', () => {
    denied.add('conversation_reply');
    const wrapper = shallowMount(ComposeConversation);

    expect(wrapper.findComponent(Popover).exists()).toBe(false);
  });
});
