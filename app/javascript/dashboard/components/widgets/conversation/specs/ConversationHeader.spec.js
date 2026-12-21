import { shallowMount } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import ConversationHeader from '../ConversationHeader.vue';
import ConversationCallMenu from '../ConversationCallMenu.vue';
import MoreActions from '../MoreActions.vue';

const mockWidth = ref(0);
const mockOneLine = ref(false);
const mockChat = ref({});
let mockRouteName = 'inbox_conversation';

vi.mock('@vueuse/core', async importOriginal => ({
  ...(await importOriginal()),
  useElementSize: () => ({ width: mockWidth }),
  useMediaQuery: () => mockOneLine,
}));
vi.mock('vue-i18n', () => ({ useI18n: () => ({ t: key => key }) }));
vi.mock('../../BackButton.vue', () => ({
  default: { name: 'BackButton', props: ['backUrl'], template: '<i />' },
}));
vi.mock('../MoreActions.vue', () => ({
  default: { props: ['compact'], template: '<i />' },
}));
vi.mock('vue-router', () => ({
  useRoute: () => ({ params: {}, name: mockRouteName }),
}));
vi.mock('vuex', async importOriginal => ({
  ...(await importOriginal()),
  useStore: () => ({
    getters: {
      getSelectedChat: mockChat.value,
      getCurrentAccountId: 1,
      'contacts/getContact': () => ({ name: 'Cliente Fictícia' }),
      'inboxes/getInbox': () => ({ id: 3 }),
      'inboxes/getInboxes': [{ id: 3 }],
    },
  }),
}));
vi.mock('dashboard/composables/useInbox', () => ({
  useInbox: () => ({ isAnEmailChannel: ref(false) }),
}));
vi.mock('dashboard/composables/useSessionVerification', () => ({
  useSessionVerification: () => ({ isUnverifiedSession: ref(false) }),
}));
vi.mock('dashboard/composables/useNarrowTouchScreen', () => ({
  useNarrowTouchScreen: () => ref(false),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings: ref({}), updateUISettings: vi.fn() }),
}));

const mountHeader = async ({ width, oneLine = false, chat = {} }) => {
  mockWidth.value = width;
  mockOneLine.value = oneLine;
  mockChat.value = {
    id: 42,
    status: 'open',
    meta: { sender: { id: 5 } },
    messaging_window: { status: 'open' },
    ...chat,
  };
  const wrapper = shallowMount(ConversationHeader, {
    props: { chat: mockChat.value },
    global: { mocks: { $t: key => key } },
  });
  await nextTick();
  return {
    callIcon: wrapper.findComponent(ConversationCallMenu).props('iconOnly'),
    resolveIcon: wrapper.findComponent(MoreActions).props('compact'),
  };
};

describe('ConversationHeader buttons', () => {
  it.each([
    ['a wide column', 700, { callIcon: false, resolveIcon: false }],
    ['a tablet', 310, { callIcon: true, resolveIcon: false }],
    ['a very narrow column', 260, { callIcon: true, resolveIcon: true }],
    [
      'the first draw, not measured yet',
      0,
      { callIcon: false, resolveIcon: false },
    ],
  ])('fit on their own line in %s', async (_, width, expected) => {
    expect(await mountHeader({ width })).toEqual(expected);
  });

  it('leave room for the SLA label', async () => {
    const chat = { applied_sla: { id: 9 } };

    expect(await mountHeader({ width: 400, chat })).toEqual({
      callIcon: true,
      resolveIcon: false,
    });
  });

  it('leave room for the name when they share one line', async () => {
    expect(await mountHeader({ width: 470, oneLine: true })).toEqual({
      callIcon: true,
      resolveIcon: false,
    });
    expect(await mountHeader({ width: 500, oneLine: true })).toEqual({
      callIcon: false,
      resolveIcon: false,
    });
  });
});

describe('ConversationHeader way back', () => {
  const backUrl = ({ from, name }) => {
    mockRouteName = name;
    window.history.replaceState({ back: from }, '');
    mockWidth.value = 700;
    mockChat.value = {
      id: 42,
      status: 'open',
      meta: { sender: { id: 5 } },
    };
    return shallowMount(ConversationHeader, {
      props: { chat: mockChat.value, showBackButton: true },
      global: { mocks: { $t: key => key } },
    })
      .findComponent({ name: 'BackButton' })
      .props('backUrl');
  };

  afterEach(() => {
    mockRouteName = 'inbox_conversation';
    window.history.replaceState(null, '');
  });

  it('leads from a phone call to "Ligações", with the filters of before', () => {
    const list = '/app/accounts/1/calls?situation=missed&page=2';
    const name = 'call_conversation';
    expect(backUrl({ name, from: list })).toBe(list);
    expect(backUrl({ name, from: null })).toBe('/app/accounts/1/calls');
    expect(backUrl({ name, from: '/app/accounts/1/reminders' })).toBe(
      '/app/accounts/1/calls'
    );
  });

  it('leads from any other conversation to its list', () => {
    expect(
      backUrl({ name: 'inbox_conversation', from: '/app/accounts/1/calls' })
    ).toBe('/app/accounts/1/dashboard');
  });
});
