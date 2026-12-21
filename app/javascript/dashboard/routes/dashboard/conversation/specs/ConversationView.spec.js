import { flushPromises, shallowMount } from '@vue/test-utils';
import { createMemoryHistory, createRouter } from 'vue-router';
import { createStore } from 'vuex';
import { ref } from 'vue';
import ChatList from 'dashboard/components/ChatList.vue';
import ConversationView from '../ConversationView.vue';
import conversationRoutes from '../conversation.routes';

const mockExpanded = ref(false);
vi.mock('dashboard/store', () => ({ default: {} }));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({
    uiSettings: ref({}),
    updateUISettings: vi.fn(),
    isOnExpandedLayout: mockExpanded,
  }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountId: ref(2) }),
}));
vi.mock('dashboard/composables/useContactConversationNavigation', () => ({
  CONTACT_CONVERSATION_NAVIGATION: 'navigation',
  useContactConversationNavigation: () => ({}),
}));

// Fictitious inboxes and conversations only.
const INBOXES = {
  3: { id: 3, channel_type: 'Channel::Whatsapp' },
  4: { id: 4, channel_type: 'Channel::Email' },
  12: { id: 12, channel_type: 'Channel::TwilioVoice' },
};
const PHONE = {
  id: 55,
  inbox_id: 12,
  meta: { channel: 'Channel::TwilioVoice' },
};
const WHATSAPP = {
  id: 7,
  inbox_id: 3,
  meta: { channel: 'Channel::Whatsapp' },
};

const ConversationBox = {
  name: 'ConversationBox',
  props: ['isOnExpandedLayout'],
  template: '<i />',
};
const page = name => ({ name, component: { template: '<i />' } });

describe('ConversationView', () => {
  let router;
  let dispatch;

  // `loaded`: conversations of the list; any other one comes from the server.
  const visit = async (address, loaded = []) => {
    const chats = ref(loaded);
    const store = createStore({
      state: { route: null },
      mutations: {
        route: (state, name) => {
          state.route = name;
        },
      },
      getters: {
        getAllConversations: () => chats.value,
        getSelectedChat: () => ({}),
        'inboxes/getInbox': () => id => INBOXES[id] || {},
      },
    });
    dispatch = vi
      .spyOn(store, 'dispatch')
      .mockImplementation(async (action, id) => {
        if (action !== 'getConversation') return;
        chats.value = [
          ...chats.value,
          [PHONE, WHATSAPP].find(chat => chat.id === Number(id)),
        ];
      });
    router = createRouter({
      history: createMemoryHistory('/app'),
      routes: [
        ...conversationRoutes.routes
          .filter(route => !route.redirect)
          .map(route => ({
            ...route,
            path: route.path.replace('/app', ''),
            component: ConversationView,
            beforeEnter: undefined,
          })),
        { path: '/accounts/:accountId/calls', ...page('call_log') },
        {
          path: '/accounts/:accountId/webmail/:folder',
          ...page('webmail_folder'),
        },
        {
          path: '/accounts/:accountId/webmail/:folder/:conversationId',
          ...page('webmail_thread'),
        },
      ],
    });
    router.afterEach(to => store.commit('route', to.fullPath));
    await router.push(`/accounts/2${address}`);
    const { matched, params } = router.currentRoute.value;
    const { props } = matched[0];
    const wrapper = shallowMount(ConversationView, {
      props: props.default({ params }),
      global: { plugins: [store, router], stubs: { ConversationBox } },
    });
    // The view stays mounted between its own routes, as in the app.
    router.afterEach(to => {
      if (to.matched[0].components.default === ConversationView)
        wrapper.setProps({
          inboxId: 0,
          conversationType: '',
          ...to.matched[0].props.default(to),
        });
    });
    await flushPromises();
    return wrapper;
  };
  const current = () => router.currentRoute.value;

  beforeEach(() => {
    mockExpanded.value = false;
  });

  it('opens an old link of a phone inbox in "Ligações", filtered by it', async () => {
    await visit('/inbox/12');
    expect(current()).toMatchObject({
      name: 'call_log',
      query: { channel: 'inbox-12' },
    });
  });

  it('keeps the other inboxes here and the emails in the Webmail', async () => {
    await visit('/inbox/3');
    expect(current().name).toBe('inbox_dashboard');
    await visit('/inbox/4');
    expect(current().name).toBe('webmail_folder');
  });

  // A phone call never opens as a conversation: its window over "Ligações" does.
  const callWindow = (query = {}) => ({
    name: 'call_log',
    params: { accountId: '2' },
    query: { conversation: '55', ...query },
  });
  const openedAsConversation = () =>
    dispatch.mock.calls.some(
      ([action, chat]) => action === 'setActiveChat' && chat?.data === PHONE
    );

  it('opens a phone conversation as the window of its call, at the message of the link', async () => {
    await visit('/conversations/55?messageId=9', [PHONE]);
    expect(current()).toMatchObject(callWindow({ messageId: '9' }));
    expect(openedAsConversation()).toBe(false);
  });

  it('loads the call when the link has its inbox, and opens its window', async () => {
    await visit('/inbox/12/conversations/55');
    expect(current()).toMatchObject(callWindow());
    expect(openedAsConversation()).toBe(false);
  });

  it('sends the old address of the conversation of a call to the window of the call', async () => {
    const callRoute = conversationRoutes.routes.find(
      ({ name }) => name === 'call_conversation'
    );
    expect(callRoute.component).toBeUndefined();
    expect(
      callRoute.redirect({
        params: { accountId: '2', conversation_id: '55' },
        query: { messageId: '9' },
      })
    ).toEqual({
      name: 'call_log',
      params: { accountId: '2' },
      query: { conversation: '55', messageId: '9' },
    });
    expect(
      callRoute.redirect({
        params: { accountId: '2', conversation_id: '55' },
        query: {},
      }).query
    ).toEqual({ conversation: '55' });
  });

  it('keeps the list next to the other conversations', async () => {
    const wrapper = await visit('/conversations/7', [WHATSAPP]);
    expect(current().name).toBe('inbox_conversation');
    expect(wrapper.findComponent(ChatList).exists()).toBe(true);
    expect(
      wrapper.findComponent(ConversationBox).props('isOnExpandedLayout')
    ).toBe(false);
  });
});
