import { flushPromises, shallowMount } from '@vue/test-utils';
import { createStore } from 'vuex';
import { ref } from 'vue';
import ChatList from '../ChatList.vue';
import ConversationList from '../ConversationList.vue';

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => ({ name: 'home', params: { accountId: 1 }, query: {} }),
  useRouter: () => ({ push: vi.fn(), replace: vi.fn() }),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings: ref({}) }),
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

const listedIds = async (chats, props = {}) => {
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
