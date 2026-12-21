import { flushPromises, shallowMount } from '@vue/test-utils';
import ConversationVideoCallButton from './ConversationVideoCallButton.vue';

const mocks = vi.hoisted(() => ({
  alert: vi.fn(),
  start: vi.fn(),
  join: vi.fn(),
  findOpen: vi.fn(),
}));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/store', () => ({
  useMapGetter: () => ({ value: 1 }),
}));
vi.mock('dashboard/composables/useConversationVideoCall', () => ({
  useConversationVideoCall: () => ({ state: { active: false }, ...mocks }),
}));

const Dialog = {
  name: 'Dialog',
  props: ['disableConfirmButton'],
  emits: ['confirm'],
  methods: { open() {}, close() {} },
  template: '<div><slot /></div>',
};
const warning = '[data-test-id="conversation-video-call-blacklisted"]';

const openDialog = async answer => {
  mocks.findOpen.mockResolvedValue(answer);
  const wrapper = shallowMount(ConversationVideoCallButton, {
    props: { conversationId: 1 },
    global: { stubs: { Dialog } },
  });
  await wrapper.vm.open();
  await flushPromises();
  return wrapper;
};

describe('ConversationVideoCallButton', () => {
  beforeEach(() => vi.clearAllMocks());

  it('does not start a call with a contact in the blacklist', async () => {
    const wrapper = await openDialog({
      payload: null,
      can_reply: false,
      blocked_reason: 'contact_blacklisted',
    });

    expect(wrapper.find(warning).exists()).toBe(true);
    expect(
      wrapper.getComponent({ name: 'Dialog' }).props('disableConfirmButton')
    ).toBe(true);
  });

  it('says why when the server refuses the call', async () => {
    const wrapper = await openDialog({ payload: null, can_reply: true });
    expect(wrapper.find(warning).exists()).toBe(false);

    mocks.start.mockRejectedValue({
      response: { data: { blocked_reason: 'contact_blacklisted' } },
    });
    wrapper.getComponent({ name: 'Dialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith(
      'CONVERSATION_VIDEO_CALL.CONFIRM.BLACKLISTED'
    );
  });
});
