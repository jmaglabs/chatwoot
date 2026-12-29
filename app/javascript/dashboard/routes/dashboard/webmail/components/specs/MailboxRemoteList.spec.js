import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import WebmailAPI from 'dashboard/api/webmail';
import MailboxRemoteList from '../MailboxRemoteList.vue';

vi.mock('dashboard/api/webmail', () => ({
  default: { getRemoteMessages: vi.fn() },
}));

const messages = [
  {
    id: '9-31',
    subject: 'Proposta',
    from: { name: 'Ana', email: 'ana@exemplo.com' },
    to: [],
    date: 1765900000,
    unread: true,
    has_attachments: true,
  },
  {
    id: '9-12',
    subject: '',
    from: { name: null, email: 'bia@exemplo.com' },
    to: [],
    date: 1765800000,
    unread: false,
    has_attachments: false,
  },
];

const respondWith = (payload, meta = {}) =>
  WebmailAPI.getRemoteMessages.mockResolvedValue({
    data: {
      payload,
      meta: {
        total: payload.length,
        page: 1,
        per_page: 25,
        approximate_order: false,
        searched_terms: null,
        ...meta,
      },
    },
  });

const mountList = async (props = {}) => {
  const wrapper = mount(MailboxRemoteList, {
    props: {
      accountId: 1,
      inboxId: 7,
      folderId: 'abc',
      folder: { id: 'abc', name: 'Projetos', role: null },
      ...props,
    },
    global: { stubs: { RouterLink: RouterLinkStub } },
  });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, dataTest) => wrapper.find(`[data-test="${dataTest}"]`);

describe('MailboxRemoteList', () => {
  beforeEach(() => {
    WebmailAPI.getRemoteMessages.mockReset();
    respondWith(messages, { total: 60, page: 2 });
  });

  it('lists the emails without actions that change them', async () => {
    const wrapper = await mountList({ page: 2 });

    expect(WebmailAPI.getRemoteMessages).toHaveBeenCalledWith({
      inboxId: 7,
      folderId: 'abc',
      page: 2,
      query: '',
    });
    expect(find(wrapper, 'remote-list-title').text()).toBe('Projetos');
    const row = find(wrapper, 'thread-row-9-31');
    expect(row.text()).toContain('Ana');
    expect(row.text()).toContain('Proposta');
    expect(row.find('input').exists()).toBe(false);
    expect(find(wrapper, 'thread-star').exists()).toBe(false);
    expect(find(wrapper, 'thread-row-9-12').text()).toContain(
      'WEBMAIL.LIST.NO_SUBJECT'
    );
    expect(wrapper.findComponent(RouterLinkStub).props('to')).toEqual({
      name: 'webmail_remote_message',
      params: { accountId: 1, remoteFolderId: 'abc', remoteMessageId: '9-31' },
      query: { inbox_id: '7', page: '2' },
    });
    expect(wrapper.text()).toContain('WEBMAIL.REMOTE.NOTICE');
  });

  it('moves between pages', async () => {
    const wrapper = await mountList({ page: 2 });

    await find(wrapper, 'remote-previous-page').trigger('click');
    await find(wrapper, 'remote-next-page').trigger('click');
    expect(wrapper.emitted('page')).toEqual([[1], [3]]);
  });

  it('keeps the rows while an email is open', async () => {
    const wrapper = await mountList();
    await wrapper.setProps({ active: false });
    await wrapper.setProps({ active: true });
    await flushPromises();

    expect(WebmailAPI.getRemoteMessages).toHaveBeenCalledTimes(1);
    expect(find(wrapper, 'thread-row-9-31').exists()).toBe(true);
  });

  it('loads again when the folder changes or on refresh', async () => {
    const wrapper = await mountList();
    await wrapper.setProps({ folderId: 'def' });
    await flushPromises();
    await find(wrapper, 'remote-refresh').trigger('click');

    expect(
      WebmailAPI.getRemoteMessages.mock.calls.map(([{ folderId }]) => folderId)
    ).toEqual(['abc', 'def', 'def']);
    expect(wrapper.emitted('reloadFolders')).toHaveLength(1);
  });

  it('says what was searched and when the order is not exact', async () => {
    respondWith(messages, {
      searched_terms: ['promo', 'es'],
      approximate_order: true,
    });
    const wrapper = await mountList({ query: 'promoções' });
    const notes = find(wrapper, 'remote-notes').text();

    expect(notes).toContain('WEBMAIL.SEARCH.RESULTS');
    expect(notes).toContain('WEBMAIL.REMOTE.SEARCH_FIELDS');
    expect(notes).toContain('WEBMAIL.REMOTE.SEARCHED_TERMS');
    expect(notes).toContain('WEBMAIL.REMOTE.APPROXIMATE_ORDER');
  });

  it('tells when the folder is empty', async () => {
    respondWith([]);
    const wrapper = await mountList();

    expect(find(wrapper, 'remote-list-empty').text()).toContain(
      'WEBMAIL.REMOTE.EMPTY'
    );
    expect(find(wrapper, 'remote-notes').exists()).toBe(false);
  });

  it('tells the reason of a failure and reloads a folder that is gone', async () => {
    WebmailAPI.getRemoteMessages.mockRejectedValue({
      response: {
        status: 422,
        data: { error: 'A pasta sumiu.', code: 'remote_folder_missing' },
      },
    });
    const wrapper = await mountList();
    const error = find(wrapper, 'remote-list-error');

    expect(error.text()).toContain('A pasta sumiu.');
    expect(wrapper.emitted('reloadFolders')).toHaveLength(1);

    respondWith(messages);
    await error.find('button').trigger('click');
    await flushPromises();
    expect(find(wrapper, 'thread-row-9-31').exists()).toBe(true);
  });
});
