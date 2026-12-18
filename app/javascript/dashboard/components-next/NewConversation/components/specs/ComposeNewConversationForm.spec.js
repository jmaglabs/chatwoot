import { shallowMount } from '@vue/test-utils';
import ComposeNewConversationForm from '../ComposeNewConversationForm.vue';
import ActionButtons from '../ActionButtons.vue';
import MessageEditor from '../MessageEditor.vue';
import TemplateRequiredNotice from '../TemplateRequiredNotice.vue';
import { INBOX_TYPES } from 'dashboard/helper/inbox';

vi.mock('dashboard/composables/useCopilotReply', () => ({
  useCopilotReply: () => ({ reset: vi.fn() }),
}));
vi.mock('dashboard/composables/useKeyboardEvents', () => ({
  useKeyboardEvents: vi.fn(),
}));

const whatsappWeb = {
  id: 1,
  name: 'Sales',
  channelType: INBOX_TYPES.WHATSAPP,
  provider: 'waha',
};
const officialWhatsapp = {
  id: 2,
  name: 'Support',
  channelType: INBOX_TYPES.WHATSAPP,
  provider: 'whatsapp_cloud',
};
const twilioWhatsapp = {
  id: 3,
  name: 'Twilio',
  channelType: INBOX_TYPES.TWILIO,
  medium: 'whatsapp',
};

const mountForm = props =>
  shallowMount(ComposeNewConversationForm, {
    props: {
      formState: { message: 'Hello', attachedFiles: [] },
      contactConversationsUiFlags: {},
      contactsUiFlags: {},
      currentUser: { id: 5 },
      ...props,
    },
  });

const pickContactFor = async (contactInboxes, props = {}) => {
  const wrapper = mountForm(props);
  await wrapper.setProps({ selectedContact: { id: 7, contactInboxes } });
  return wrapper.emitted('updateTargetInbox');
};

describe('ComposeNewConversationForm', () => {
  describe('inbox that sends', () => {
    it('is the one on screen', async () => {
      const updates = await pickContactFor([whatsappWeb, officialWhatsapp], {
        currentInboxId: 2,
      });

      expect(updates).toEqual([[expect.objectContaining({ id: 2 })]]);
    });

    it('is the only one that can send', async () => {
      const updates = await pickContactFor([whatsappWeb], {
        currentInboxId: 99,
      });

      expect(updates).toEqual([[expect.objectContaining({ id: 1 })]]);
    });

    it('is left to the person when there is more than one', async () => {
      const updates = await pickContactFor([whatsappWeb, officialWhatsapp], {
        currentInboxId: 99,
      });

      expect(updates).toBeUndefined();
    });
  });

  it.each([
    ['official WhatsApp', officialWhatsapp],
    ['Twilio WhatsApp', twilioWhatsapp],
  ])('asks for a template on %s', (_, targetInbox) => {
    const wrapper = mountForm({ targetInbox });

    expect(wrapper.findComponent(TemplateRequiredNotice).exists()).toBe(true);
    expect(wrapper.findComponent(MessageEditor).exists()).toBe(false);
  });

  it('sends free text on WhatsApp Web, which has no templates', async () => {
    const wrapper = mountForm({
      targetInbox: { ...whatsappWeb, sourceId: '5521900000000' },
      selectedContact: { id: 7, contactInboxes: [whatsappWeb] },
    });
    const actionButtons = wrapper.findComponent(ActionButtons);

    expect(wrapper.findComponent(TemplateRequiredNotice).exists()).toBe(false);
    expect(wrapper.findComponent(MessageEditor).exists()).toBe(true);
    expect(actionButtons.props('isWhatsappInbox')).toBe(false);

    actionButtons.vm.$emit('sendMessage');
    await vi.waitFor(() =>
      expect(wrapper.emitted('createConversation')).toBeTruthy()
    );
    expect(wrapper.emitted('createConversation')[0][0]).toMatchObject({
      isFromWhatsApp: false,
      payload: { sourceId: '5521900000000', message: { content: 'Hello' } },
    });
  });
});
