import { flushPromises, shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import Banner from 'dashboard/components/ui/Banner.vue';
import ReplyBoxBanner from '../ReplyBoxBanner.vue';
import ConversationApi from 'dashboard/api/inbox/conversation';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

vi.mock('dashboard/api/inbox/conversation', () => ({
  default: { assignAgent: vi.fn() },
}));

vi.mock('vue-i18n', () => ({
  useI18n: () => ({ t: key => key }),
}));

vi.mock('dashboard/composables', () => ({
  useAlert: vi.fn(),
}));

const account = settings => ({
  getCurrentRole: () => 'agent',
  getCurrentAccountId: () => 1,
  'accounts/getAccount': () => () => ({ settings }),
});
const FREE = { reply_only_assignee: false };

describe('ReplyBoxBanner', () => {
  const currentUser = { id: 7 };

  it.each([
    ['a colleague', { id: 3, name: 'Ana' }, 'User', false],
    ['the AI', { id: 3, name: 'Luna' }, 'AgentBot', true],
    ['nobody', null, null, true],
  ])(
    'offers to take the conversation of %s without permission to pass on',
    (_, assignee, assigneeType, isOffered) => {
      denied.add('conversation_assign');
      const chat = {
        id: 1,
        status: 'open',
        meta: { assignee, assignee_type: assigneeType },
      };
      const wrapper = shallowMount(ReplyBoxBanner, {
        props: { message: 'Olá' },
        global: {
          plugins: [
            createStore({
              getters: {
                ...account(FREE),
                getSelectedChat: () => chat,
                getCurrentUser: () => currentUser,
                'conversationLiveStatus/getAiActivity': () => () => null,
              },
            }),
          ],
          mocks: { $t: key => key },
        },
      });

      expect(wrapper.findComponent(Banner).exists()).toBe(isOffered);
    }
  );

  it.each([false, true])(
    'only updates takeover after assignment succeeds (fails: %s)',
    async requestFails => {
      const setCurrentChatAssignee = vi.fn();
      const changeStatus = vi.fn();
      ConversationApi.assignAgent.mockReset();
      if (requestFails) {
        ConversationApi.assignAgent.mockRejectedValue(new Error('Failed'));
      } else {
        ConversationApi.assignAgent.mockResolvedValue({ data: currentUser });
      }
      const store = createStore({
        state: {
          chat: {
            id: 1,
            status: 'pending',
            meta: {
              assignee: { id: 3, name: 'Captain' },
              assignee_type: 'Captain::Assistant',
            },
          },
        },
        getters: {
          ...account(FREE),
          getSelectedChat: state => state.chat,
          getCurrentUser: () => currentUser,
        },
        actions: {
          setCurrentChatAssignee,
        },
        mutations: { CHANGE_CONVERSATION_STATUS: changeStatus },
      });
      const wrapper = shallowMount(ReplyBoxBanner, {
        global: {
          plugins: [store],
          mocks: {
            $t: key => key,
          },
        },
      });

      const banner = wrapper.findComponent(Banner);
      expect(banner.exists()).toBe(true);
      banner.vm.$emit('primaryAction');
      await flushPromises();

      expect(ConversationApi.assignAgent).toHaveBeenCalledWith({
        conversationId: 1,
        agentId: currentUser.id,
        assigneeType: 'User',
      });
      if (requestFails) {
        expect(setCurrentChatAssignee).not.toHaveBeenCalled();
        expect(changeStatus).not.toHaveBeenCalled();
        expect(wrapper.findComponent(Banner).exists()).toBe(true);
        return;
      }
      expect(changeStatus).toHaveBeenCalledWith(expect.anything(), {
        conversationId: 1,
        status: 'open',
        snoozedUntil: null,
      });
      expect(setCurrentChatAssignee).toHaveBeenCalledWith(expect.anything(), {
        conversationId: 1,
        assignee: currentUser,
        assigneeType: 'User',
      });
    }
  );

  it('leaves taking it to the lock strip when only the assignee answers', () => {
    const wrapper = shallowMount(ReplyBoxBanner, {
      props: { message: 'Olá' },
      global: {
        plugins: [
          createStore({
            getters: {
              ...account({}),
              getSelectedChat: () => ({
                id: 1,
                status: 'open',
                meta: { assignee: null },
              }),
              getCurrentUser: () => currentUser,
              'conversationLiveStatus/getAiActivity': () => () => null,
            },
          }),
        ],
        mocks: { $t: key => key },
      },
    });

    expect(wrapper.findComponent(Banner).exists()).toBe(false);
  });

  describe('AI working hint', () => {
    const buildStore = aiActivity =>
      createStore({
        state: { chat: { id: 1, status: 'open', meta: {} } },
        getters: {
          ...account(FREE),
          getSelectedChat: state => state.chat,
          getCurrentUser: () => currentUser,
          'conversationLiveStatus/getAiActivity': () => () => aiActivity,
        },
      });
    const mountWith = (aiActivity, props) =>
      shallowMount(ReplyBoxBanner, {
        props,
        global: {
          plugins: [buildStore(aiActivity)],
          mocks: { $t: key => key },
        },
      });
    const typing = () => ({
      state: 'typing',
      expires_at: Math.floor(Date.now() / 1000) + 30,
    });
    const hint = wrapper => wrapper.find('[role="status"]');

    it('says the AI is answering while a person writes a reply', () => {
      const wrapper = mountWith(typing(), { message: 'Olá' });
      expect(hint(wrapper).text()).toBe(
        'CONVERSATION.LIVE_STATUS.COMPOSING_HINT'
      );
    });

    it('stays hidden with an empty box, a private note or no AI work', () => {
      expect(hint(mountWith(typing(), { message: '' })).exists()).toBe(false);
      expect(
        hint(
          mountWith(typing(), { message: 'Olá', isOnPrivateNote: true })
        ).exists()
      ).toBe(false);
      expect(hint(mountWith(null, { message: 'Olá' })).exists()).toBe(false);
    });
  });
});
