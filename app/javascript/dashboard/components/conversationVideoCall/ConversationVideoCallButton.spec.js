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

const openDialog = async (answer, props = {}) => {
  mocks.findOpen.mockResolvedValue(answer);
  const wrapper = shallowMount(ConversationVideoCallButton, {
    props: { conversationId: 1, ...props },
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

  it('asks to take a pending conversation first, and still joins an open call', async () => {
    const mustTake = '[data-test-id="conversation-video-call-must-take"]';
    const answer = { payload: null, can_reply: true };
    const wrapper = await openDialog(answer, { mustTake: true });
    const dialog = wrapper.getComponent({ name: 'Dialog' });
    expect(wrapper.find(mustTake).exists()).toBe(true);
    expect(dialog.props('disableConfirmButton')).toBe(true);

    const joining = await openDialog(
      { ...answer, payload: { id: 3 } },
      { mustTake: true }
    );
    expect(joining.find(mustTake).exists()).toBe(false);
    expect(
      joining.getComponent({ name: 'Dialog' }).props('disableConfirmButton')
    ).toBe(false);
  });

  it('says to take the conversation when the server refuses it as pending', async () => {
    const wrapper = await openDialog({ payload: null, can_reply: true });
    mocks.start.mockRejectedValue({
      response: { data: { reason: 'pending' } },
    });
    wrapper.getComponent({ name: 'Dialog' }).vm.$emit('confirm');
    await flushPromises();

    expect(mocks.alert).toHaveBeenCalledWith(
      'CONVERSATION_VIDEO_CALL.CONFIRM.MUST_TAKE'
    );
  });
});
