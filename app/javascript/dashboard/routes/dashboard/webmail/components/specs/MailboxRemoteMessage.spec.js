import { flushPromises, mount } from '@vue/test-utils';
import WebmailAPI from 'dashboard/api/webmail';
import { useAlert } from 'dashboard/composables';
import { downloadBlob } from 'dashboard/helper/downloadHelper';
import MailboxRemoteMessage from '../MailboxRemoteMessage.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));

const { router } = vi.hoisted(() => ({ router: { push: vi.fn() } }));
vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRouter: () => router,
}));

vi.mock('dashboard/api/webmail', () => ({
  default: {
    getRemoteMessage: vi.fn(),
    openRemoteConversation: vi.fn(),
    downloadRemoteAttachment: vi.fn(),
  },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/helper/downloadHelper', () => ({ downloadBlob: vi.fn() }));

const MailboxMessageCard = {
  props: ['message', 'thread', 'repliable', 'downloadingIndex'],
  emits: ['reply', 'download'],
  template: '<div data-test="card" />',
};

const message = {
  id: '9-31',
  content_attributes: { email: { subject: 'Proposta' } },
  remote_attachments: [{ index: 0, name: 'proposta.pdf', size: 10 }],
};
const target = { inboxId: 7, folderId: 'abc', messageId: '9-31' };

const respondWith = (canOpen = true) =>
  WebmailAPI.getRemoteMessage.mockResolvedValue({
    data: { payload: message, meta: { can_open: canOpen } },
  });

const mountMessage = async () => {
  const wrapper = mount(MailboxRemoteMessage, {
    props: {
      accountId: 1,
      account: { id: 7, name: 'Vendas', email: 'vendas@exemplo.com' },
      folderId: 'abc',
      messageId: '9-31',
      page: 2,
      query: 'nota',
    },
    global: { stubs: { MailboxMessageCard } },
  });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, dataTest) => wrapper.find(`[data-test="${dataTest}"]`);

describe('MailboxRemoteMessage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    denied.clear();
    respondWith();
  });

  it('shows the email and goes back to the same list', async () => {
    const wrapper = await mountMessage();

    expect(WebmailAPI.getRemoteMessage).toHaveBeenCalledWith(target);
    expect(find(wrapper, 'remote-message-subject').text()).toBe('Proposta');
    expect(wrapper.findComponent(MailboxMessageCard).props()).toMatchObject({
      message,
      thread: { inbox_email: 'vendas@exemplo.com', inbox_name: 'Vendas' },
      repliable: true,
    });

    await find(wrapper, 'remote-back').trigger('click');
    expect(router.push).toHaveBeenCalledWith({
      name: 'webmail_remote_folder',
      params: { accountId: 1, remoteFolderId: 'abc' },
      query: { inbox_id: '7', page: '2', q: 'nota' },
    });
  });

  it('answers in the conversation of the email', async () => {
    WebmailAPI.openRemoteConversation.mockResolvedValue({
      data: { conversation_id: 12, message_id: 80 },
    });
    const wrapper = await mountMessage();
    find(wrapper, 'remote-reply_all').trigger('click');
    find(wrapper, 'remote-reply').trigger('click');
    await flushPromises();

    expect(WebmailAPI.openRemoteConversation).toHaveBeenCalledExactlyOnceWith(
      target
    );
    expect(router.push).toHaveBeenCalledExactlyOnceWith({
      name: 'webmail_thread',
      params: { accountId: 1, folder: 'inbox', conversationId: '12' },
      query: { inbox_id: '7', reply: 'reply_all', message: '80' },
    });
    expect(wrapper.emitted('changed')).toHaveLength(1);
  });

  it('stays on the email when the conversation does not open', async () => {
    WebmailAPI.openRemoteConversation.mockRejectedValue({
      response: { status: 422, data: { error: 'Sem remetente.' } },
    });
    const wrapper = await mountMessage();
    wrapper
      .findComponent(MailboxMessageCard)
      .vm.$emit('reply', { mode: 'forward', message });
    await flushPromises();

    expect(useAlert).toHaveBeenCalledWith('Sem remetente.');
    expect(router.push).not.toHaveBeenCalled();
    expect(find(wrapper, 'remote-forward').element.disabled).toBe(false);
  });

  it('explains why an email of the account itself has no answer', async () => {
    respondWith(false);
    const wrapper = await mountMessage();

    expect(find(wrapper, 'remote-reply-buttons').exists()).toBe(false);
    expect(find(wrapper, 'remote-cannot-reply').exists()).toBe(true);
    expect(wrapper.findComponent(MailboxMessageCard).props('repliable')).toBe(
      false
    );
  });

  it('offers no answer to a role that only reads', async () => {
    denied.add('conversation_reply');
    const wrapper = await mountMessage();

    expect(find(wrapper, 'remote-reply-buttons').exists()).toBe(false);
    expect(find(wrapper, 'remote-cannot-reply').exists()).toBe(false);
  });

  it('downloads a file and tells when it fails', async () => {
    const file = new Blob(['pdf']);
    WebmailAPI.downloadRemoteAttachment.mockResolvedValueOnce({ data: file });
    const wrapper = await mountMessage();
    const card = wrapper.findComponent(MailboxMessageCard);

    card.vm.$emit('download', message.remote_attachments[0]);
    await flushPromises();
    expect(WebmailAPI.downloadRemoteAttachment).toHaveBeenCalledWith({
      ...target,
      index: 0,
    });
    expect(downloadBlob).toHaveBeenCalledWith('proposta.pdf', file);

    WebmailAPI.downloadRemoteAttachment.mockRejectedValueOnce(new Error('x'));
    card.vm.$emit('download', message.remote_attachments[0]);
    await flushPromises();
    expect(useAlert).toHaveBeenCalledWith('WEBMAIL.REMOTE.DOWNLOAD_ERROR');
    expect(card.props('downloadingIndex')).toBeNull();
  });

  it('tells why the email does not open and tries again', async () => {
    WebmailAPI.getRemoteMessage.mockRejectedValueOnce({
      response: { status: 422, data: { error: 'Grande demais.' } },
    });
    const wrapper = await mountMessage();
    expect(find(wrapper, 'remote-message-error').text()).toContain(
      'Grande demais.'
    );

    await find(wrapper, 'remote-message-retry').trigger('click');
    await flushPromises();
    expect(find(wrapper, 'card').exists()).toBe(true);
  });
});
