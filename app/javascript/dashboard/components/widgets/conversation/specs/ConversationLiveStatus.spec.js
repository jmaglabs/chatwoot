import { flushPromises, shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ConversationLiveStatus from '../ConversationLiveStatus.vue';
import conversationLiveStatus from 'dashboard/store/modules/conversationLiveStatus';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => `${key}${JSON.stringify(params || {})}`,
  }),
}));

// jsdom has no layout: the test calls the resize callback itself.
const resize = vi.hoisted(() => ({ callback: null }));
vi.mock('@vueuse/core', async importOriginal => ({
  ...(await importOriginal()),
  useResizeObserver: (target, callback) => {
    resize.callback = callback;
  },
}));

const buildStore = ({ typingUsers = [] } = {}) =>
  createStore({
    getters: {
      getCurrentUserID: () => 7,
      'conversationTypingStatus/getUserList': () => () => typingUsers,
    },
    modules: {
      conversationLiveStatus: {
        ...conversationLiveStatus,
        state: { viewers: {}, aiActivity: {} },
      },
    },
  });

const mountWith = store =>
  shallowMount(ConversationLiveStatus, {
    props: { conversationId: 4 },
    global: { plugins: [store] },
  });

const find = (wrapper, id) => wrapper.find(`[data-test-id="${id}"]`);

describe('ConversationLiveStatus', () => {
  it('shows nothing when nobody else is around', () => {
    const wrapper = mountWith(buildStore());
    expect(find(wrapper, 'conversation-live-status').exists()).toBe(false);
  });

  it('shows what the AI is doing, with the agent name on hover', async () => {
    const store = buildStore();
    const wrapper = mountWith(store);
    await store.dispatch('conversationLiveStatus/setAiActivity', {
      conversationId: 4,
      activity: {
        state: 'tool',
        tool: 'Consultar pedido',
        agent_name: 'Assistente Demo',
        expires_at: Math.floor(Date.now() / 1000) + 60,
      },
    });

    const pill = find(wrapper, 'ai-activity');
    expect(pill.text()).toContain(
      'CONVERSATION.LIVE_STATUS.AI.TOOL{"tool":"Consultar pedido"}'
    );
    expect(pill.attributes('role')).toBe('status');
    expect(pill.attributes('title')).toBe('Assistente Demo');
  });

  it('shows who is typing', () => {
    const wrapper = mountWith(
      buildStore({ typingUsers: [{ id: 8, type: 'user', name: 'Ana' }] })
    );
    expect(find(wrapper, 'typing-users').text()).toContain(
      'TYPING.ONE{"user":"Ana"}'
    );
  });

  it('lists the other people viewing, never yourself', async () => {
    const store = buildStore();
    const wrapper = mountWith(store);
    await store.dispatch('conversationLiveStatus/setViewers', {
      conversationId: 4,
      viewers: [
        { id: 7, name: 'Eu' },
        { id: 8, name: 'Ana', available_name: 'Ana' },
      ],
    });

    expect(find(wrapper, 'conversation-viewers').text()).toContain(
      'CONVERSATION.LIVE_STATUS.VIEWERS.ONE{"user":"Ana"}'
    );

    await store.dispatch('conversationLiveStatus/setViewers', {
      conversationId: 4,
      viewers: [{ id: 7, name: 'Eu' }],
    });
    expect(find(wrapper, 'conversation-viewers').exists()).toBe(false);
  });

  it('tells the list how tall it is, and 0 once nothing shows', async () => {
    try {
      const store = createStore({
        state: { typing: [{ id: 9, name: 'Ana' }] },
        mutations: {
          stop(state) {
            state.typing = [];
          },
        },
        getters: {
          getCurrentUserID: () => 7,
          'conversationTypingStatus/getUserList': state => () => state.typing,
        },
        modules: {
          conversationLiveStatus: {
            ...conversationLiveStatus,
            state: { viewers: {}, aiActivity: {} },
          },
        },
      });
      const wrapper = mountWith(store);
      await flushPromises();
      expect(find(wrapper, 'typing-users').exists()).toBe(true);
      resize.callback([{ contentRect: { height: 29.4 } }]);
      expect(wrapper.emitted('height').at(-1)).toEqual([30]);

      store.commit('stop');
      await wrapper.vm.$nextTick();
      expect(find(wrapper, 'conversation-live-status').exists()).toBe(false);
      expect(wrapper.emitted('height').at(-1)).toEqual([0]);
    } finally {
      resize.callback = null;
    }
  });
});
