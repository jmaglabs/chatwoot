import { defineComponent, ref } from 'vue';
import { mount } from '@vue/test-utils';
import MessageMeta from '../MessageMeta.vue';
import { provideMessageContext } from '../provider.js';
import { MESSAGE_STATUS, MESSAGE_TYPES } from '../constants';

const inboxFlags = vi.hoisted(() => ({ whatsapp: true }));

vi.mock('dashboard/composables/useInbox', async () => {
  const { computed } = await import('vue');
  const no = computed(() => false);
  return {
    useInbox: () => ({
      isAFacebookInbox: no,
      isALineChannel: no,
      isAPIInbox: no,
      isASmsInbox: no,
      isATelegramChannel: no,
      isATwilioChannel: no,
      isAWebWidgetInbox: no,
      isAWhatsAppChannel: computed(() => inboxFlags.whatsapp),
      isAnEmailChannel: no,
      isAnInstagramChannel: no,
      isATiktokChannel: no,
    }),
  };
});

const mountMeta = ({
  messageType = MESSAGE_TYPES.OUTGOING,
  contentAttributes = {},
  whatsapp = true,
} = {}) => {
  inboxFlags.whatsapp = whatsapp;
  const Host = defineComponent({
    components: { MessageMeta },
    setup() {
      provideMessageContext({
        status: ref(MESSAGE_STATUS.DELIVERED),
        isPrivate: ref(false),
        createdAt: ref(1797449544),
        sourceId: ref('true_5511977776666@c.us_ABC'),
        messageType: ref(messageType),
        contentAttributes: ref(contentAttributes),
      });
    },
    template: '<MessageMeta />',
  });

  return mount(Host, {
    global: {
      stubs: { Icon: { template: '<i data-icon />' }, MessageStatus: true },
      directives: { tooltip: {} },
    },
  });
};

const phoneLabel = wrapper =>
  wrapper.find('[data-test-id="message-sent-from-phone"]');

describe('MessageMeta', () => {
  it('marks WhatsApp messages typed on the linked phone', () => {
    const wrapper = mountMeta({ contentAttributes: { externalEcho: true } });

    expect(phoneLabel(wrapper).exists()).toBe(true);
    expect(phoneLabel(wrapper).text()).toBe('CONVERSATION.SENT_FROM_PHONE');
  });

  it('leaves dashboard replies and other channels unmarked', () => {
    expect(phoneLabel(mountMeta()).exists()).toBe(false);
    expect(
      phoneLabel(
        mountMeta({
          contentAttributes: { externalEcho: true },
          whatsapp: false,
        })
      ).exists()
    ).toBe(false);
    expect(
      phoneLabel(
        mountMeta({
          messageType: MESSAGE_TYPES.INCOMING,
          contentAttributes: { externalEcho: true },
        })
      ).exists()
    ).toBe(false);
  });

  it('shows the edited mark until the message is deleted', () => {
    const edited = mountMeta({ contentAttributes: { isEdited: true } });
    expect(edited.find('[data-test-id="message-edited"]').text()).toBe(
      'CONVERSATION.EDITED'
    );

    const deleted = mountMeta({
      contentAttributes: { isEdited: true, deleted: true },
    });
    expect(deleted.find('[data-test-id="message-edited"]').exists()).toBe(
      false
    );
  });
});
