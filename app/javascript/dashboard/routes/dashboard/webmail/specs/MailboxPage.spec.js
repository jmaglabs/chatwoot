import { nextTick, reactive, ref } from 'vue';
import {
  enableAutoUnmount,
  flushPromises,
  mount,
  RouterLinkStub,
} from '@vue/test-utils';
import WebmailAPI from 'dashboard/api/webmail';
import { emitter } from 'shared/helpers/mitt';
import { BUS_EVENTS } from 'shared/constants/busEvents';
import MailboxPage from '../MailboxPage.vue';
import MailboxFolderNav from '../components/MailboxFolderNav.vue';
import { getStoredInboxId, storeInboxId } from '../helpers/selectedAccount';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

const { router, state, store, getters, stubs } = vi.hoisted(() => {
  const stub = (name, props, emits) => ({
    name,
    props,
    emits,
    template: `<div data-test="${name}" />`,
  });
  return {
    router: { push: vi.fn(), replace: vi.fn() },
    state: { route: null },
    store: { dispatch: vi.fn() },
    getters: {},
    stubs: {
      MailboxThreadList: stub(
        'MailboxThreadList',
        [
          'accountId',
          'folder',
          'label',
          'inboxId',
          'query',
          'threads',
          'meta',
          'isLoading',
          'hasError',
          'showInbox',
          'labels',
        ],
        ['refresh', 'changed', 'patch', 'page']
      ),
      MailboxThreadView: stub(
        'MailboxThreadView',
        [
          'accountId',
          'threadId',
          'folder',
          'label',
          'inboxId',
          'page',
          'query',
          'draftId',
          'threads',
          'labels',
          'refreshToken',
        ],
        ['read', 'changed', 'patch']
      ),
      MailboxRemoteList: stub(
        'MailboxRemoteList',
        [
          'accountId',
          'inboxId',
          'folderId',
          'folder',
          'page',
          'query',
          'active',
        ],
        ['page', 'reloadFolders']
      ),
      MailboxRemoteMessage: stub(
        'MailboxRemoteMessage',
        ['accountId', 'account', 'folderId', 'messageId', 'page', 'query'],
        ['changed']
      ),
      MailboxDraftList: stub(
        'MailboxDraftList',
        ['accountId', 'inboxId', 'page', 'showInbox'],
        ['changed', 'page']
      ),
      MailboxComposer: stub(
        'MailboxComposer',
        ['accountId', 'inboxId', 'accounts', 'draftId'],
        ['changed']
      ),
    },
  };
});

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRoute: () => state.route,
  useRouter: () => router,
}));

vi.mock('dashboard/composables/store', () => ({
  useStore: () => store,
  useMapGetter: key => getters[key],
}));

vi.mock('dashboard/api/webmail', () => ({
  default: {
    getFolders: vi.fn(),
    getThreads: vi.fn(),
    getRemoteFolders: vi.fn(),
  },
}));

// The heavy views have their own specs; here only their wiring matters.
vi.mock('../components/MailboxThreadList.vue', () => ({
  default: stubs.MailboxThreadList,
}));
vi.mock('../components/MailboxThreadView.vue', () => ({
  default: stubs.MailboxThreadView,
}));
vi.mock('../components/MailboxRemoteList.vue', () => ({
  default: stubs.MailboxRemoteList,
}));
vi.mock('../components/MailboxRemoteMessage.vue', () => ({
  default: stubs.MailboxRemoteMessage,
}));
vi.mock('../components/MailboxDraftList.vue', () => ({
  default: stubs.MailboxDraftList,
}));
vi.mock('../components/MailboxComposer.vue', () => ({
  default: stubs.MailboxComposer,
}));

enableAutoUnmount(afterEach);

const accounts = [
  {
    id: 4,
    name: 'Suporte',
    email: 'suporte@acme.com',
    unread_count: 3,
    needs_reconnect: false,
  },
  {
    id: 7,
    name: 'Vendas',
    email: 'vendas@acme.com',
    unread_count: 0,
    needs_reconnect: false,
  },
];

const threads = [
  { id: 11, subject: 'Pedido 123', unread: true, starred: false },
  { id: 12, subject: 'Boleto', unread: false, starred: false },
];

const labels = [{ id: 1, title: 'parceiros', color: '#1f93ff' }];

// Mirrors vue-router: navigating replaces the params and query of the
// current route, with params as strings.
const setRoute = ({ name, params = {}, query = {} }) => {
  state.route.name = name;
  state.route.params = Object.fromEntries(
    Object.entries(params).map(([key, value]) => [key, String(value)])
  );
  state.route.query = { ...query };
};

const mountPage = async ({
  name = 'webmail_dashboard',
  params = {},
  query = {},
} = {}) => {
  setRoute({ name, params: { accountId: 1, ...params }, query });
  const wrapper = mount(MailboxPage, {
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, dataTest) => wrapper.find(`[data-test="${dataTest}"]`);

const listParams = (overrides = {}) => ({
  folder: 'inbox',
  inboxId: null,
  label: null,
  query: '',
  page: 1,
  ...overrides,
});

const lastCall = mock => mock.mock.calls.at(-1);

const selectAccount = async (wrapper, option) => {
  await find(wrapper, 'account-switcher-trigger').trigger('click');
  await find(wrapper, `account-option-${option}`).trigger('click');
  await flushPromises();
};

const useFakeTimers = () =>
  vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout', 'Date'] });

describe('MailboxPage', () => {
  beforeEach(() => {
    localStorage.clear();
    state.route = reactive({
      name: 'webmail_dashboard',
      params: { accountId: '1' },
      query: {},
    });
    router.push.mockImplementation(async to => setRoute(to));
    router.replace.mockImplementation(async to => setRoute(to));

    getters['webmail/getAccounts'] = ref(accounts);
    getters['webmail/getTotalUnread'] = ref(3);
    getters['webmail/getCanConnect'] = ref(false);
    getters['webmail/getUIFlags'] = ref({
      hasFetched: true,
      isFetching: false,
      hasError: false,
    });
    getters.getCurrentUser = ref({ id: 5 });

    WebmailAPI.getFolders.mockResolvedValue({
      data: { counts: { inbox_unread: 3, drafts: 1, spam: 0 }, labels },
    });
    WebmailAPI.getThreads.mockResolvedValue({
      data: { payload: threads, meta: { total: 2, page: 1, per_page: 25 } },
    });
  });

  afterEach(() => {
    vi.useRealTimers();
  });

  describe('email accounts', () => {
    it('loads the accounts when nobody loaded them yet', async () => {
      getters['webmail/getUIFlags'].value = {
        hasFetched: false,
        isFetching: false,
        hasError: false,
      };
      const wrapper = await mountPage();

      expect(store.dispatch).toHaveBeenCalledWith('webmail/fetchAccounts');
      expect(find(wrapper, 'mailbox-loading').exists()).toBe(true);
      expect(WebmailAPI.getThreads).not.toHaveBeenCalled();

      getters['webmail/getUIFlags'].value = {
        hasFetched: true,
        isFetching: false,
        hasError: false,
      };
      await flushPromises();

      expect(find(wrapper, 'mailbox-loading').exists()).toBe(false);
      expect(WebmailAPI.getThreads).toHaveBeenCalledWith(listParams());
    });

    it('reuses the accounts the sidebar already loaded', async () => {
      await mountPage();

      expect(store.dispatch).not.toHaveBeenCalled();
    });

    it('opens "all accounts" when no account was chosen before', async () => {
      const wrapper = await mountPage();

      expect(router.replace).not.toHaveBeenCalled();
      expect(WebmailAPI.getFolders).toHaveBeenCalledWith({ inboxId: null });
      expect(WebmailAPI.getThreads).toHaveBeenCalledWith(listParams());
      expect(
        wrapper.findComponent(stubs.MailboxThreadList).props()
      ).toMatchObject({
        accountId: 1,
        folder: 'inbox',
        inboxId: null,
        threads,
        meta: { total: 2, page: 1, perPage: 25 },
        showInbox: true,
        labels,
      });
      expect(find(wrapper, 'account-switcher-trigger').text()).toContain(
        'WEBMAIL.ACCOUNTS.ALL'
      );
      expect(find(wrapper, 'folder-count-inbox').text()).toBe('3');
    });

    it('restores the remembered account and puts it in the address', async () => {
      storeInboxId({ userId: 5, accountId: 1, inboxId: 7 });
      const wrapper = await mountPage();

      expect(router.replace).toHaveBeenCalledWith({
        name: 'webmail_dashboard',
        params: { accountId: '1' },
        query: { inbox_id: '7' },
      });
      // Nothing loads for "all accounts" before the redirect.
      expect(WebmailAPI.getThreads.mock.calls).toEqual([
        [listParams({ inboxId: 7 })],
      ]);
      expect(WebmailAPI.getFolders.mock.calls).toEqual([[{ inboxId: 7 }]]);
      expect(
        wrapper.findComponent(stubs.MailboxThreadList).props()
      ).toMatchObject({ inboxId: 7, showInbox: false });
      expect(find(wrapper, 'account-switcher-trigger').text()).toContain(
        'Vendas'
      );
    });

    it('drops an account the user cannot open from the address', async () => {
      await mountPage({ query: { inbox_id: '99', q: 'pedido' } });

      expect(router.replace).toHaveBeenCalledWith({
        name: 'webmail_dashboard',
        params: { accountId: '1' },
        query: { q: 'pedido' },
      });
      expect(WebmailAPI.getThreads.mock.calls).toEqual([
        [listParams({ query: 'pedido' })],
      ]);
    });

    it('switches the account from the top bar and remembers it', async () => {
      const wrapper = await mountPage({
        name: 'webmail_folder',
        params: { folder: 'sent' },
        query: { q: 'boleto', page: '2' },
      });
      await selectAccount(wrapper, 7);

      expect(getStoredInboxId({ userId: 5, accountId: 1 })).toBe(7);
      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_folder',
        params: { accountId: 1, folder: 'sent' },
        query: { inbox_id: '7', q: 'boleto' },
      });
      expect(lastCall(WebmailAPI.getThreads)).toEqual([
        listParams({ folder: 'sent', inboxId: 7, query: 'boleto' }),
      ]);
      expect(lastCall(WebmailAPI.getFolders)).toEqual([{ inboxId: 7 }]);
      expect(find(wrapper, 'account-switcher-trigger').text()).toContain(
        'Vendas'
      );
    });

    it('goes back to all accounts and forgets the choice', async () => {
      storeInboxId({ userId: 5, accountId: 1, inboxId: 7 });
      const wrapper = await mountPage({ query: { inbox_id: '7' } });
      await selectAccount(wrapper, 'all');

      expect(getStoredInboxId({ userId: 5, accountId: 1 })).toBeNull();
      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_dashboard',
        params: { accountId: 1 },
        query: {},
      });
      expect(lastCall(WebmailAPI.getThreads)).toEqual([listParams()]);
      expect(
        wrapper.findComponent(stubs.MailboxThreadList).props('showInbox')
      ).toBe(true);
    });

    it('keeps the compose form open when the account changes', async () => {
      const wrapper = await mountPage({
        name: 'webmail_compose',
        query: { draft: '31' },
      });

      expect(WebmailAPI.getThreads).not.toHaveBeenCalled();
      expect(
        wrapper.findComponent(stubs.MailboxComposer).props()
      ).toMatchObject({ accountId: 1, inboxId: null, draftId: 31, accounts });
      expect(
        find(wrapper, 'folder-inbox').attributes('aria-current')
      ).toBeUndefined();

      await selectAccount(wrapper, 4);

      expect(router.push).not.toHaveBeenCalled();
      expect(router.replace).toHaveBeenCalledWith({
        name: 'webmail_compose',
        params: { accountId: 1 },
        query: { inbox_id: '4', draft: '31' },
      });
      expect(getStoredInboxId({ userId: 5, accountId: 1 })).toBe(4);
      expect(
        wrapper.findComponent(stubs.MailboxComposer).props('inboxId')
      ).toBe(4);
      expect(WebmailAPI.getThreads).not.toHaveBeenCalled();
    });
  });

  describe('folders and labels', () => {
    it('loads the folder or label in the address', async () => {
      const wrapper = await mountPage({
        name: 'webmail_folder',
        params: { folder: 'sent' },
      });

      expect(WebmailAPI.getThreads).toHaveBeenCalledWith(
        listParams({ folder: 'sent' })
      );
      expect(find(wrapper, 'folder-sent').attributes('aria-current')).toBe(
        'page'
      );
      expect(
        wrapper.findComponent(stubs.MailboxThreadList).props('folder')
      ).toBe('sent');

      setRoute({
        name: 'webmail_label',
        params: { accountId: 1, label: 'parceiros' },
      });
      await flushPromises();

      expect(lastCall(WebmailAPI.getThreads)).toEqual([
        listParams({ folder: 'all', label: 'parceiros' }),
      ]);
      expect(
        wrapper.findComponent(stubs.MailboxThreadList).props()
      ).toMatchObject({ folder: null, label: 'parceiros' });
      expect(find(wrapper, 'label-parceiros').attributes('aria-current')).toBe(
        'page'
      );
      expect(
        find(wrapper, 'folder-sent').attributes('aria-current')
      ).toBeUndefined();
      // Folder counts do not depend on the open folder.
      expect(WebmailAPI.getFolders).toHaveBeenCalledTimes(1);
    });

    it('shows the drafts without loading threads', async () => {
      const wrapper = await mountPage({
        name: 'webmail_folder',
        params: { folder: 'drafts' },
      });

      expect(WebmailAPI.getThreads).not.toHaveBeenCalled();
      expect(WebmailAPI.getFolders).toHaveBeenCalledWith({ inboxId: null });
      expect(wrapper.findComponent(stubs.MailboxThreadList).exists()).toBe(
        false
      );
      const drafts = wrapper.findComponent(stubs.MailboxDraftList);
      expect(drafts.props()).toMatchObject({
        accountId: 1,
        inboxId: null,
        page: 1,
        showInbox: true,
      });

      drafts.vm.$emit('page', 2);

      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_folder',
        params: { accountId: 1, folder: 'drafts' },
        query: { page: '2' },
      });
    });

    it('opens a thread with its list for previous and next', async () => {
      const wrapper = await mountPage({
        name: 'webmail_thread',
        params: { folder: 'inbox', conversationId: 11 },
        query: { page: '2' },
      });

      expect(WebmailAPI.getThreads).toHaveBeenCalledWith(
        listParams({ page: 2 })
      );
      expect(wrapper.findComponent(stubs.MailboxThreadList).exists()).toBe(
        false
      );
      expect(
        wrapper.findComponent(stubs.MailboxThreadView).props()
      ).toMatchObject({
        accountId: 1,
        threadId: 11,
        folder: 'inbox',
        page: 2,
        threads,
        labels,
        refreshToken: 0,
      });
    });

    it('marks the row read and refreshes the counts after reading', async () => {
      const wrapper = await mountPage({
        name: 'webmail_thread',
        params: { folder: 'inbox', conversationId: 11 },
      });
      WebmailAPI.getFolders.mockClear();

      wrapper.findComponent(stubs.MailboxThreadView).vm.$emit('read', 11);
      await flushPromises();

      expect(
        wrapper.findComponent(stubs.MailboxThreadView).props('threads')[0]
      ).toMatchObject({ id: 11, unread: false });
      expect(WebmailAPI.getFolders).toHaveBeenCalledTimes(1);
      expect(store.dispatch).toHaveBeenCalledWith('webmail/fetchAccounts');
    });
  });

  describe('list events', () => {
    it('refreshes quietly after an action and visibly on refresh', async () => {
      const wrapper = await mountPage();
      const list = () => wrapper.findComponent(stubs.MailboxThreadList);
      WebmailAPI.getFolders.mockClear();
      WebmailAPI.getThreads.mockClear();
      WebmailAPI.getThreads.mockReturnValue(new Promise(() => {}));

      list().vm.$emit('changed', { action: 'archive', ids: [11] });
      await nextTick();

      expect(WebmailAPI.getThreads).toHaveBeenCalledTimes(1);
      expect(list().props('isLoading')).toBe(false);
      expect(list().props('threads')).toEqual(threads);
      expect(WebmailAPI.getFolders).toHaveBeenCalledTimes(1);
      expect(store.dispatch).toHaveBeenCalledWith('webmail/fetchAccounts');

      list().vm.$emit('refresh');
      await nextTick();

      expect(WebmailAPI.getThreads).toHaveBeenCalledTimes(2);
      expect(list().props('isLoading')).toBe(true);
    });

    it('patches rows and changes pages', async () => {
      const wrapper = await mountPage({ query: { q: 'pedido' } });
      const list = wrapper.findComponent(stubs.MailboxThreadList);

      list.vm.$emit('patch', { ids: [12], changes: { starred: true } });
      await nextTick();

      expect(list.props('threads')[1]).toMatchObject({
        id: 12,
        starred: true,
      });

      list.vm.$emit('page', 3);

      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_dashboard',
        params: { accountId: 1 },
        query: { page: '3', q: 'pedido' },
      });
    });
  });

  describe('search', () => {
    it('searches the open folder and clears the search', async () => {
      const wrapper = await mountPage({
        name: 'webmail_folder',
        params: { folder: 'sent' },
      });
      await find(wrapper, 'mailbox-search-input').setValue('  boleto ');
      await find(wrapper, 'mailbox-search').trigger('submit');
      await flushPromises();

      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_folder',
        params: { accountId: 1, folder: 'sent' },
        query: { q: 'boleto' },
      });
      expect(lastCall(WebmailAPI.getThreads)).toEqual([
        listParams({ folder: 'sent', query: 'boleto' }),
      ]);
      expect(find(wrapper, 'mailbox-search-input').element.value).toBe(
        'boleto'
      );

      await find(wrapper, 'mailbox-search-clear').trigger('click');
      await flushPromises();

      expect(lastCall(router.push)).toEqual([
        {
          name: 'webmail_folder',
          params: { accountId: 1, folder: 'sent' },
          query: {},
        },
      ]);
      expect(find(wrapper, 'mailbox-search-input').element.value).toBe('');
      expect(find(wrapper, 'mailbox-search-clear').exists()).toBe(false);
    });

    it('clears the search with Escape', async () => {
      const wrapper = await mountPage({ query: { q: 'pedido' } });
      const input = find(wrapper, 'mailbox-search-input');

      expect(input.element.value).toBe('pedido');

      await input.trigger('keydown', { key: 'Escape' });

      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_dashboard',
        params: { accountId: 1 },
        query: {},
      });
    });

    it('searches the inbox from the drafts', async () => {
      const wrapper = await mountPage({
        name: 'webmail_folder',
        params: { folder: 'drafts' },
      });
      await find(wrapper, 'mailbox-search-input').setValue('contrato');
      await find(wrapper, 'mailbox-search').trigger('submit');

      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_dashboard',
        params: { accountId: 1 },
        query: { q: 'contrato' },
      });
    });
  });

  it('opens the compose form with the selected account', async () => {
    const wrapper = await mountPage({ query: { inbox_id: '4' } });
    await find(wrapper, 'compose-button').trigger('click');
    await flushPromises();

    expect(router.push).toHaveBeenCalledWith({
      name: 'webmail_compose',
      params: { accountId: 1 },
      query: { inbox_id: '4' },
    });
    expect(wrapper.findComponent(stubs.MailboxComposer).props('inboxId')).toBe(
      4
    );
  });

  describe('on small screens', () => {
    it('opens and closes the folder menu', async () => {
      const wrapper = await mountPage();
      const openButton = find(wrapper, 'open-folders');

      expect(find(wrapper, 'mobile-folders').exists()).toBe(false);
      expect(openButton.attributes('aria-expanded')).toBe('false');

      await openButton.trigger('click');

      expect(find(wrapper, 'mobile-folders').exists()).toBe(true);
      expect(openButton.attributes('aria-expanded')).toBe('true');

      wrapper.findAllComponents(MailboxFolderNav)[1].vm.$emit('navigate');
      await nextTick();
      expect(find(wrapper, 'mobile-folders').exists()).toBe(false);

      await openButton.trigger('click');
      await find(wrapper, 'mobile-folders').trigger('keydown', {
        key: 'Escape',
      });
      expect(find(wrapper, 'mobile-folders').exists()).toBe(false);

      await openButton.trigger('click');
      await find(wrapper, 'close-folders').trigger('click');
      expect(find(wrapper, 'mobile-folders').exists()).toBe(false);
    });

    it('closes the folder menu when composing', async () => {
      const wrapper = await mountPage();
      await find(wrapper, 'open-folders').trigger('click');
      await find(wrapper, 'compose-mobile').trigger('click');

      expect(find(wrapper, 'mobile-folders').exists()).toBe(false);
      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_compose',
        params: { accountId: 1 },
        query: {},
      });
    });
  });

  describe('without email accounts', () => {
    beforeEach(() => {
      getters['webmail/getAccounts'].value = [];
    });

    it('shows administrators how to connect one', async () => {
      getters['webmail/getCanConnect'].value = true;
      const wrapper = await mountPage();

      expect(find(wrapper, 'mailbox-no-accounts').text()).toContain(
        'WEBMAIL.EMPTY.NO_ACCOUNTS_ADMIN'
      );
      expect(wrapper.findComponent(RouterLinkStub).props('to')).toEqual({
        name: 'settings_inboxes_page_channel',
        params: { accountId: 1, sub_page: 'email' },
      });
      expect(find(wrapper, 'mailbox-search').exists()).toBe(false);
      expect(WebmailAPI.getFolders).not.toHaveBeenCalled();
      expect(WebmailAPI.getThreads).not.toHaveBeenCalled();
    });

    it('tells agents to ask an administrator', async () => {
      const wrapper = await mountPage();

      expect(find(wrapper, 'mailbox-no-accounts').text()).toContain(
        'WEBMAIL.EMPTY.NO_ACCOUNTS_AGENT'
      );
      expect(find(wrapper, 'mailbox-connect').exists()).toBe(false);
    });

    it('offers a retry when the accounts did not load', async () => {
      getters['webmail/getUIFlags'].value = {
        hasFetched: true,
        isFetching: false,
        hasError: true,
      };
      const wrapper = await mountPage();
      const error = find(wrapper, 'mailbox-accounts-error');

      expect(error.text()).toContain('WEBMAIL.ACCOUNTS.LOAD_ERROR');

      await error.find('button').trigger('click');

      expect(store.dispatch).toHaveBeenCalledWith('webmail/fetchAccounts');
    });
  });

  describe('realtime', () => {
    const mountThread = () =>
      mountPage({
        name: 'webmail_thread',
        params: { folder: 'inbox', conversationId: 11 },
      });

    it('refreshes once after a burst and reloads the open thread', async () => {
      const wrapper = await mountThread();
      WebmailAPI.getFolders.mockClear();
      WebmailAPI.getThreads.mockClear();
      useFakeTimers();

      emitter.emit(BUS_EVENTS.WEBMAIL_UPDATED, { conversation_id: 11 });
      emitter.emit(BUS_EVENTS.WEBMAIL_UPDATED, { id: 11 });
      emitter.emit(BUS_EVENTS.WEBMAIL_UPDATED, { id: 12 });
      vi.advanceTimersByTime(999);

      expect(WebmailAPI.getThreads).not.toHaveBeenCalled();
      expect(WebmailAPI.getFolders).not.toHaveBeenCalled();

      vi.advanceTimersByTime(1);
      await flushPromises();

      expect(WebmailAPI.getFolders).toHaveBeenCalledTimes(1);
      expect(WebmailAPI.getThreads).toHaveBeenCalledTimes(1);
      expect(WebmailAPI.getThreads).toHaveBeenCalledWith(listParams());
      expect(
        wrapper.findComponent(stubs.MailboxThreadView).props('refreshToken')
      ).toBe(1);
    });

    it('keeps the open thread when only other threads changed', async () => {
      const wrapper = await mountThread();
      WebmailAPI.getThreads.mockClear();
      useFakeTimers();

      emitter.emit(BUS_EVENTS.WEBMAIL_UPDATED, { conversation_id: 12 });
      vi.advanceTimersByTime(1000);
      await flushPromises();

      expect(WebmailAPI.getThreads).toHaveBeenCalledTimes(1);
      expect(
        wrapper.findComponent(stubs.MailboxThreadView).props('refreshToken')
      ).toBe(0);
    });
  });

  it('has no compose button for a role that only reads', async () => {
    denied.add('conversation_reply');
    const wrapper = await mountPage();

    expect(wrapper.findAll('[data-test*="compose"]')).toHaveLength(0);
    expect(router.replace).not.toHaveBeenCalled();
  });

  it.each([
    { name: 'webmail_compose' },
    { name: 'webmail_folder', params: { folder: 'drafts' } },
  ])('sends a role that only reads from $name to the inbox', async route => {
    denied.add('conversation_reply');
    await mountPage(route);

    expect(router.replace).toHaveBeenCalledWith(
      expect.objectContaining({ name: 'webmail_dashboard' })
    );
  });

  describe('folders of the provider', () => {
    const remoteAccounts = accounts.map(account => ({
      ...account,
      remote_folders: account.id === 7,
    }));
    const projects = {
      id: 'abc',
      name: 'Projetos',
      role: null,
      level: 0,
      selectable: true,
      unread_count: 1,
    };
    const openFolder = (query = {}) =>
      mountPage({
        name: 'webmail_remote_folder',
        params: { remoteFolderId: 'abc' },
        query: { inbox_id: '7', ...query },
      });

    beforeEach(() => {
      getters['webmail/getAccounts'].value = remoteAccounts;
      WebmailAPI.getRemoteFolders.mockResolvedValue({
        data: { payload: [projects], meta: { counts_pending: false } },
      });
    });

    it('asks to choose an account when there are several', async () => {
      const wrapper = await mountPage();

      expect(find(wrapper, 'remote-folders-choose').exists()).toBe(true);
      expect(WebmailAPI.getRemoteFolders).not.toHaveBeenCalled();
    });

    it('uses the only account without asking', async () => {
      getters['webmail/getAccounts'].value = [remoteAccounts[1]];
      const wrapper = await mountPage();

      expect(WebmailAPI.getRemoteFolders).toHaveBeenCalledWith({ inboxId: 7 });
      expect(find(wrapper, 'remote-folder-abc').exists()).toBe(true);
    });

    it('stay hidden for an account that cannot show them', async () => {
      const wrapper = await mountPage({ query: { inbox_id: '4' } });

      expect(find(wrapper, 'remote-folders').exists()).toBe(false);
      expect(WebmailAPI.getRemoteFolders).not.toHaveBeenCalled();
    });

    it('opens a folder with its page and search', async () => {
      const wrapper = await openFolder({ page: '2', q: 'nota' });
      const list = wrapper.findComponent(stubs.MailboxRemoteList);

      expect(WebmailAPI.getThreads).not.toHaveBeenCalled();
      expect(list.props()).toMatchObject({
        inboxId: 7,
        folderId: 'abc',
        folder: projects,
        page: 2,
        query: 'nota',
        active: true,
      });

      list.vm.$emit('page', 3);
      expect(router.push).toHaveBeenLastCalledWith({
        name: 'webmail_remote_folder',
        params: { accountId: 1, remoteFolderId: 'abc' },
        query: { inbox_id: '7', page: '3', q: 'nota' },
      });

      await find(wrapper, 'mailbox-search-input').setValue('recibo');
      await find(wrapper, 'mailbox-search').trigger('submit');
      expect(router.push).toHaveBeenLastCalledWith({
        name: 'webmail_remote_folder',
        params: { accountId: 1, remoteFolderId: 'abc' },
        query: { inbox_id: '7', q: 'recibo' },
      });
    });

    it('keeps the list behind an open email', async () => {
      const wrapper = await mountPage({
        name: 'webmail_remote_message',
        params: { remoteFolderId: 'abc', remoteMessageId: '9-31' },
        query: { inbox_id: '7' },
      });

      expect(
        wrapper.findComponent(stubs.MailboxRemoteMessage).props()
      ).toMatchObject({ folderId: 'abc', messageId: '9-31' });
      expect(
        wrapper.findComponent(stubs.MailboxRemoteList).props('active')
      ).toBe(false);
    });

    it('goes to the inbox when the other account is chosen', async () => {
      const wrapper = await openFolder();
      await selectAccount(wrapper, 4);

      expect(router.push).toHaveBeenLastCalledWith({
        name: 'webmail_dashboard',
        params: { accountId: 1 },
        query: { inbox_id: '4' },
      });
    });

    it('leaves an address of an account that cannot show them', async () => {
      await openFolder({ inbox_id: '4' });

      expect(router.replace).toHaveBeenCalledWith({
        name: 'webmail_dashboard',
        params: { accountId: 1 },
        query: { inbox_id: '4' },
      });
    });
  });
});
