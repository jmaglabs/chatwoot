import {
  config,
  enableAutoUnmount,
  flushPromises,
  shallowMount,
} from '@vue/test-utils';
import { createStore } from 'vuex';
import { ref } from 'vue';
import { useAlert } from 'dashboard/composables';
import conversationMessages from 'dashboard/i18n/locale/pt_BR/conversation.json';
import ChatList from '../ChatList.vue';
import ConversationList from '../ConversationList.vue';

const mockPush = vi.hoisted(() => vi.fn());
const mockSettings = vi.hoisted(() => ({ value: {} }));
const mockQuery = vi.hoisted(() => ({ value: {} }));
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: vi.fn(),
}));
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => ({
    name: 'home',
    params: { accountId: 1 },
    query: mockQuery.value,
  }),
  useRouter: () => ({ push: mockPush, replace: vi.fn() }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings: ref(mockSettings.value) }),
}));
vi.mock('dashboard/composables/chatlist/useBulkActions', () => ({
  useBulkActions: () => ({
    selectedConversations: ref([]),
    selectedInboxes: ref([]),
    resetBulkActions: vi.fn(),
  }),
}));
vi.mock('dashboard/composables/chatlist/useConversationStatsRefetch', () => ({
  useConversationStatsRefetch: vi.fn(),
}));
vi.mock('dashboard/composables/useConversationRequiredAttributes', () => ({
  useConversationRequiredAttributes: () => ({
    checkMissingAttributes: vi.fn(),
  }),
}));
vi.mock('shared/composables/useFilter', () => ({
  useFilter: () => ({}),
}));

// Fictitious conversations only.
const chat = (id, channel) => ({
  id,
  status: 'open',
  unread_count: 1,
  meta: { channel, assignee: { id: 2 } },
});

const FOLDER = { id: 9, name: 'Pasta', query: { payload: [] } };

// A list left on the page would also take F6 in the next test
enableAutoUnmount(afterEach);

const mountList = async (chats, props = {}, settings = {}) => {
  const byFilter = () => chats;
  const store = createStore({
    getters: {
      getConversationSortOptions: () => [],
      'accounts/getUIFlags': () => ({}),
      getAppliedConversationFiltersQuery: () => ({}),
      getCurrentUser: () => ({
        id: 2,
        accounts: [{ id: 1, permissions: ['administrator'] }],
      }),
      getFilteredConversations: () => chats,
      getMineChats: () => byFilter,
      getAllStatusChats: () => byFilter,
      getUnAssignedChats: () => byFilter,
      getParticipatingChats: () => byFilter,
      getChatListLoadingStatus: () => false,
      getSelectedInbox: () => 0,
      'conversationStats/getStats': () => ({}),
      getAppliedConversationFiltersV2: () => [],
      getAppliedContactFilter: () => null,
      'customViews/getConversationCustomViews': () => [FOLDER],
      'customViews/getActiveFolderContactId': () => null,
      'contacts/getContact': () => () => ({}),
      'agents/getAgents': () => [],
      'teams/getTeams': () => [],
      'teams/getTeam': () => () => ({}),
      'inboxes/getInboxes': () => [],
      'inboxes/getInbox': () => () => ({}),
      'campaigns/getAllCampaigns': () => [],
      'labels/getConversationLabels': () => [],
      getCurrentAccountId: () => 1,
      'accounts/getAccount': () => () => ({ id: 1, settings }),
      getConversationById: () => () => null,
      'conversationPage/getCurrentPageFilter': () => () => 0,
      'conversationPage/getHasEndReached': () => () => false,
      'attributes/getAttributesByModel': () => () => [],
    },
  });
  vi.spyOn(store, 'dispatch').mockResolvedValue();
  const wrapper = shallowMount(ChatList, {
    props,
    global: { plugins: [store], mocks: { $t: key => key } },
  });
  await flushPromises();
  return { wrapper, store };
};

const listedIds = async (chats, props = {}) => {
  const { wrapper } = await mountList(chats, props);
  return wrapper
    .findComponent(ConversationList)
    .props('conversationList')
    .map(({ id }) => id);
};

describe('ChatList', () => {
  const chats = [
    chat(1, 'Channel::Whatsapp'),
    chat(2, 'Channel::TwilioVoice'),
    chat(3, 'Channel::Email'),
    chat(4, 'Channel::WebWidget'),
  ];

  // A real-time event can bring them to the store at any moment.
  it.each([
    ['Todas', {}],
    ['Menções', { conversationType: 'mention' }],
    ['Participantes', { conversationType: 'participating' }],
    ['Não atendidas', { conversationType: 'unattended' }],
    ['uma etiqueta', { label: 'vip' }],
    ['um time', { teamId: '3' }],
    ['uma pasta', { foldersId: 9 }],
  ])('leaves phone calls and emails out of %s', async (_, props) => {
    expect(await listedIds(chats, props)).toEqual([1, 4]);
  });

  it('shows only emails beside a Webmail conversation', async () => {
    expect(await listedIds(chats, { conversationType: 'webmail' })).toEqual([
      3,
    ]);
  });
});

describe('ChatList and the F6 key', () => {
  const pressF6 = () =>
    document.dispatchEvent(
      new KeyboardEvent('keydown', {
        key: 'F6',
        bubbles: true,
        cancelable: true,
      })
    );

  beforeEach(() => mockPush.mockClear());

  it('opens the next conversation with unread messages', async () => {
    const read = { ...chat(1, 'Channel::Whatsapp'), unread_count: 0 };
    await mountList([read, chat(4, 'Channel::WebWidget')]);
    pressF6();

    expect(mockPush).toHaveBeenCalledTimes(1);
    expect(mockPush.mock.calls[0][0]).toMatch(/conversations\/4$/);
  });

  it('stays when nothing is unread', async () => {
    await mountList([{ ...chat(1, 'Channel::Whatsapp'), unread_count: 0 }]);
    pressF6();

    expect(mockPush).not.toHaveBeenCalled();
  });
});

describe('ChatList under "Conversa nova nasce pendente"', () => {
  const ON = { new_conversations_pending: true };
  const lastStatusOf = store =>
    store.dispatch.mock.calls
      .filter(([action]) => action === 'setChatStatusFilter')
      .at(-1)[1];
  const statusAskedWith = async (settings, props = {}) => {
    const { store } = await mountList([], props, settings);
    return lastStatusOf(store);
  };

  afterEach(() => {
    mockSettings.value = {};
    mockQuery.value = {};
  });

  it('starts with every status, so the new ones are in sight', async () => {
    expect(await statusAskedWith(ON)).toBe('all');
    expect(await statusAskedWith({})).toBe('open');
  });

  it.each([
    ['active', 'all'],
    ['open', 'all'],
    ['resolved', 'resolved'],
    ['pending', 'pending'],
    ['snoozed', 'snoozed'],
    ['all', 'all'],
  ])('starts with the saved %s as %s', async (status, expected) => {
    mockSettings.value = { conversations_filter_by: { status } };
    expect(await statusAskedWith(ON)).toBe(expected);
  });

  it.each(['waiting', 'whatsapp_window', 'groups', 'unattended'])(
    'keeps the open and the pending ones in "%s", the ones its number counts',
    async conversationType => {
      expect(await statusAskedWith(ON, { conversationType })).toBe('active');
      expect(await statusAskedWith({}, { conversationType })).toBe('open');
    }
  );

  it('keeps them in the list of the card "Atribuídas a mim", with the badge of each one', async () => {
    mockQuery.value = { summary: 'mine' };
    const { wrapper, store } = await mountList([], {}, ON);

    expect(lastStatusOf(store)).toBe('active');
    expect(wrapper.findComponent(ConversationList).props('showStatus')).toBe(
      true
    );
  });

  it.each([undefined, 'resolved'])(
    'keeps them from one card to another, with %s saved',
    async status => {
      mockSettings.value = { conversations_filter_by: { status } };
      const { wrapper, store } = await mountList(
        [],
        { conversationType: 'waiting' },
        ON
      );
      // eslint-disable-next-line no-restricted-syntax
      for (const conversationType of [
        'groups',
        'whatsapp_window',
        'waiting',
        'whatsapp_window',
        'groups',
        'waiting',
      ]) {
        // eslint-disable-next-line no-await-in-loop
        await wrapper.setProps({ conversationType });
        expect(lastStatusOf(store)).toBe('active');
      }

      await wrapper.setProps({ conversationType: '' });
      expect(lastStatusOf(store)).toBe(status || 'all');
    }
  );

  it('leaves the statuses of a card behind when another list opens', async () => {
    mockQuery.value = { summary: 'mine' };
    const { wrapper, store } = await mountList([], {}, ON);
    await wrapper.setProps({ label: 'vip' });
    expect(lastStatusOf(store)).toBe('all');

    await wrapper.setProps({ label: '', conversationType: 'unattended' });
    expect(lastStatusOf(store)).toBe('active');

    await wrapper.setProps({ conversationType: 'waiting' });
    expect(lastStatusOf(store)).toBe('active');

    await wrapper.setProps({ conversationType: '' });
    expect(lastStatusOf(store)).toBe('all');
  });
});

describe('ChatList and the status badge of each conversation', () => {
  const showsStatus = async (status, props = {}) => {
    mockSettings.value = { conversations_filter_by: { status } };
    const { wrapper } = await mountList([], props);
    return wrapper.findComponent(ConversationList).props('showStatus');
  };

  afterEach(() => {
    mockSettings.value = {};
  });

  it('shows it when the list has every status together', async () => {
    expect(await showsStatus('all')).toBe(true);
    expect(await showsStatus('open')).toBe(false);
    expect(await showsStatus('resolved')).toBe(false);
  });

  it('leaves the folders, which have filters of their own, as they are', async () => {
    expect(await showsStatus('all', { foldersId: 9 })).toBe(false);
  });
});

describe('ChatList and the notice of a new priority', () => {
  const [i18n] = config.global.plugins;
  const { locale } = i18n.global;

  beforeEach(() => {
    i18n.global.setLocaleMessage('pt_BR', conversationMessages);
    locale.value = 'pt_BR';
    useAlert.mockClear();
  });

  afterEach(() => {
    locale.value = 'en';
  });

  it.each([
    ['urgent', 'Urgente'],
    ['low', 'Baixa'],
    [null, 'Nenhuma'],
  ])('names the priority %s as %s', async (priority, name) => {
    const { wrapper } = await mountList([chat(7, 'Channel::Whatsapp')]);

    wrapper.vm.assignPriority(priority, 7);
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith(
      `Alterada a prioridade do ID da conversa 7 para ${name}`
    );
  });
});
