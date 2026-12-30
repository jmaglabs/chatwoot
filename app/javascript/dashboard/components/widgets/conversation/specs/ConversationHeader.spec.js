import { enableAutoUnmount, shallowMount } from '@vue/test-utils';
import { nextTick, ref } from 'vue';
import ConversationHeader from '../ConversationHeader.vue';
import ConversationCallMenu from '../ConversationCallMenu.vue';
import MoreActions from '../MoreActions.vue';
import { requestedWindow } from 'dashboard/composables/useAttendanceWindows';
import AiSilenceBadge from 'dashboard/routes/dashboard/crm/alerts/AiSilenceBadge.vue';

const mockWidth = ref(0);
const mockOneLine = ref(false);
const mockPhone = ref(false);
const mockChat = ref({});
let mockRouteName = 'inbox_conversation';
let mockRuleOn = false;
const mockPush = vi.fn();
const mockDispatch = vi.fn(() => Promise.resolve());
const mockCan = vi.fn(() => true);
const me = { id: 7, account_id: 1, name: 'Agente [TESTE]' };

function mockStore() {
  return {
    getters: {
      getSelectedChat: mockChat.value,
      getCurrentAccountId: 1,
      'contacts/getContact': () => ({ name: 'Cliente Fictícia' }),
      'inboxes/getInbox': () => ({ id: 3 }),
      'inboxes/getInboxes': [{ id: 3 }],
      getCurrentUser: me,
      getCurrentRole: 'agent',
      'accounts/getAccount': () => ({
        settings: { reply_only_assignee: mockRuleOn },
      }),
    },
    dispatch: mockDispatch,
  };
}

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
  useRouter: () => ({ push: mockPush }),
}));
vi.mock('vuex', async importOriginal => ({
  ...(await importOriginal()),
  useStore: () => mockStore(),
}));
vi.mock('dashboard/composables/useInbox', () => ({
  useInbox: () => ({ isAnEmailChannel: ref(false) }),
}));
vi.mock('dashboard/composables/useSessionVerification', () => ({
  useSessionVerification: () => ({ isUnverifiedSession: ref(false) }),
}));
vi.mock('dashboard/composables/useNarrowTouchScreen', () => ({
  useNarrowTouchScreen: () => mockPhone,
}));
vi.mock('dashboard/composables/useAdmin', () => ({
  useAdmin: () => ({ isAdmin: ref(false) }),
}));
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: mockCan }),
}));
vi.mock('dashboard/composables', async importOriginal => ({
  ...(await importOriginal()),
  useAlert: vi.fn(),
}));
vi.mock('dashboard/composables/useUISettings', () => ({
  useUISettings: () => ({ uiSettings: ref({}), updateUISettings: vi.fn() }),
}));

// A header left on the page would also take the keys of the next test
enableAutoUnmount(afterEach);

const drawHeader = async ({
  width,
  oneLine = false,
  chat = {},
  aiSilent = false,
}) => {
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
    global: {
      mocks: { $t: key => key },
      config: { globalProperties: { $store: mockStore() } },
    },
  });
  await nextTick();
  wrapper.findComponent(AiSilenceBadge).vm.$emit('shown', aiSilent);
  await nextTick();
  return wrapper;
};

const mountHeader = async options => {
  const wrapper = await drawHeader(options);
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

describe('ConversationHeader with the AI quiet', () => {
  it('leaves room for its icon only while there is one', async () => {
    const icons = { callIcon: true, resolveIcon: true };
    expect(await mountHeader({ width: 310, aiSilent: true })).toEqual(icons);
    expect(
      await mountHeader({ width: 500, oneLine: true, aiSilent: true })
    ).toEqual({ callIcon: true, resolveIcon: false });
  });

  it('gives the place of the photo to the name on a small phone', async () => {
    mockPhone.value = true;
    const hasPhoto = async (width, aiSilent) => {
      const wrapper = await drawHeader({ width, aiSilent });
      return wrapper
        .find('[data-testid="conversation-header-avatar"]')
        .exists();
    };
    expect(await hasPhoto(344, true)).toBe(false);
    expect(await hasPhoto(344, false)).toBe(true);
    expect(await hasPhoto(359, true)).toBe(true);
    mockPhone.value = false;
  });

  it('shows the icon in an inbox without the messaging window too', async () => {
    mockWidth.value = 700;
    mockChat.value = { id: 42, status: 'open', meta: { sender: { id: 5 } } };
    const wrapper = shallowMount(ConversationHeader, {
      props: { chat: mockChat.value },
      global: {
        mocks: { $t: key => key },
        config: { globalProperties: { $store: mockStore() } },
      },
    });
    expect(wrapper.findComponent(AiSilenceBadge).props('conversationId')).toBe(
      42
    );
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
      global: {
        mocks: { $t: key => key },
        config: { globalProperties: { $store: mockStore() } },
      },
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

describe('ConversationHeader keys', () => {
  const press = (key, target = document.body) =>
    target.dispatchEvent(
      new KeyboardEvent('keydown', { key, bubbles: true, cancelable: true })
    );
  const mountWith = (meta = {}) => {
    mockWidth.value = 700;
    mockChat.value = {
      id: 42,
      status: 'open',
      meta: { sender: { id: 5 }, ...meta },
    };
    return shallowMount(ConversationHeader, {
      props: { chat: mockChat.value },
      global: {
        mocks: { $t: key => key },
        config: { globalProperties: { $store: mockStore() } },
      },
      attachTo: document.body,
    });
  };
  let wrapper;

  beforeEach(() => {
    mockPush.mockClear();
    mockDispatch.mockClear();
    mockCan.mockReturnValue(true);
  });
  afterEach(() => {
    document.body.innerHTML = '';
    mockRouteName = 'inbox_conversation';
  });

  it('goes back to the list on Escape', () => {
    wrapper = mountWith();
    press('Escape');
    expect(mockPush).toHaveBeenCalledWith('/app/accounts/1/dashboard');
  });

  it('stays while the cursor is in the reply box', () => {
    wrapper = mountWith();
    document.body.insertAdjacentHTML('beforeend', '<textarea></textarea>');
    const field = document.querySelector('textarea');
    field.focus();
    press('Escape', field);
    expect(mockPush).not.toHaveBeenCalled();
  });

  it('stays out of pages that are not a conversation', () => {
    mockRouteName = 'search';
    wrapper = mountWith();
    press('Escape');
    expect(mockPush).not.toHaveBeenCalled();
  });

  it('assigns the conversation to me on F2', () => {
    wrapper = mountWith();
    press('F2');
    expect(mockDispatch).toHaveBeenCalledWith('assignAgent', {
      conversationId: 42,
      agentId: 7,
      assigneeType: 'User',
    });
  });

  it('asks in a window on F2 when only the assignee answers', () => {
    mockRuleOn = true;
    requestedWindow.value = null;
    wrapper = mountWith();
    press('F2');

    expect(mockDispatch).not.toHaveBeenCalled();
    expect(requestedWindow.value).toMatchObject({
      kind: 'confirm',
      title: 'CONVERSATION_ATTENDANCE.TAKE.TITLE',
    });
    mockRuleOn = false;
  });

  it('takes it from the AI, but from a person only with the right to assign', () => {
    wrapper = mountWith({ assignee: { id: 3 }, assignee_type: 'AiAgent' });
    mockCan.mockReturnValue(false);
    press('F2');
    expect(mockDispatch).toHaveBeenCalledWith(
      'assignAgent',
      expect.objectContaining({ agentId: 7 })
    );
    wrapper.unmount();
    mockDispatch.mockClear();

    wrapper = mountWith({ assignee: { id: 3 }, assignee_type: 'User' });
    press('F2');
    expect(mockDispatch).not.toHaveBeenCalled();
  });

  it('does nothing on F2 when the conversation is already mine', () => {
    wrapper = mountWith({ assignee: { id: 7 }, assignee_type: 'User' });
    press('F2');
    expect(mockDispatch).not.toHaveBeenCalled();
  });
});
