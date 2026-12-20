import { shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import ConversationLiveStatus from '../ConversationLiveStatus.vue';
import conversationLiveStatus from 'dashboard/store/modules/conversationLiveStatus';

vi.mock('vue-i18n', () => ({
  useI18n: () => ({
    t: (key, params) => `${key}${JSON.stringify(params || {})}`,
  }),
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
});
