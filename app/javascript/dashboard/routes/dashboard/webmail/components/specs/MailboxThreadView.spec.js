import { flushPromises, mount, RouterLinkStub } from '@vue/test-utils';
import WebmailAPI from 'dashboard/api/webmail';
import ConversationApi from 'dashboard/api/inbox/conversation';
import MessageApi from 'dashboard/api/inbox/message';
import { useAlert } from 'dashboard/composables';
import MailboxThreadView from '../MailboxThreadView.vue';

const denied = vi.hoisted(() => new Set());
vi.mock('dashboard/composables/usePolicy', () => ({
  usePolicy: () => ({ can: permission => !denied.has(permission) }),
}));
afterEach(() => denied.clear());

const { router } = vi.hoisted(() => ({
  router: { push: vi.fn(), replace: vi.fn() },
}));

vi.mock('vue-router', async importOriginal => ({
  ...(await importOriginal()),
  useRouter: () => router,
}));

vi.mock('dashboard/api/webmail', () => ({
  default: {
    getThread: vi.fn(),
    getDraft: vi.fn(),
    bulkUpdate: vi.fn(),
    deleteThread: vi.fn(),
  },
}));

vi.mock('dashboard/api/inbox/conversation', () => ({
  default: { markMessageRead: vi.fn() },
}));

vi.mock('dashboard/api/inbox/message', () => ({
  default: { retry: vi.fn() },
}));

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));

const MailboxMessageCard = {
  props: ['message', 'thread', 'expanded', 'collapsible', 'retrying'],
  emits: ['toggle', 'reply', 'retry'],
  template: `
    <div
      :data-test="'card-' + message.id"
      :data-expanded="String(expanded)"
      :data-collapsible="String(collapsible)"
      :data-status="message.status"
      :data-retrying="String(retrying)"
    >
      <button type="button" data-test="card-retry" @click="$emit('retry', message)" />
      <button type="button" data-test="card-toggle" @click="$emit('toggle')" />
      <button
        type="button"
        data-test="card-forward"
        @click="$emit('reply', { mode: 'forward', message })"
      />
    </div>
  `,
};

const MailboxReplyComposer = {
  props: ['thread', 'message', 'mode', 'draft'],
  emits: ['sent', 'close'],
  template: `
    <div
      data-test="reply-composer"
      :data-mode="mode"
      :data-message="message && message.id"
      :data-draft="draft && draft.id"
    >
      <button type="button" data-test="composer-sent" @click="$emit('sent')" />
      <button type="button" data-test="composer-close" @click="$emit('close')" />
    </div>
  `,
};

const MailboxLabelMenu = {
  props: ['labels', 'selected'],
  emits: ['select'],
  template: `
    <div>
      <button
        v-for="label in labels"
        :key="label.title"
        type="button"
        :data-test="'pick-' + label.title"
        :data-selected="String(selected.includes(label.title))"
        @click="$emit('select', label.title)"
      />
    </div>
  `,
};

const Dialog = {
  props: ['title', 'description', 'confirmButtonLabel', 'isLoading', 'type'],
  emits: ['confirm'],
  data: () => ({ isOpen: false }),
  methods: {
    open() {
      this.isOpen = true;
    },
    close() {
      this.isOpen = false;
    },
  },
  template: `
    <div v-if="isOpen" data-test="delete-dialog" :data-type="type">
      <button type="button" data-test="delete-confirm" @click="$emit('confirm')" />
    </div>
  `,
};

const baseThread = {
  id: 42,
  subject: 'Pedido 123',
  unread: false,
  starred: false,
  labels: ['vip'],
  status: 'open',
  mailbox_folder: 'inbox',
  can_delete: false,
  inbox_id: 4,
  inbox_name: 'Suporte',
  inbox_email: 'suporte@acme.com',
  contact: { name: 'Ana', email: 'ana@cliente.com' },
};

const messages = [
  { id: 1, message_type: 0, content: 'Olá', private: false },
  { id: 2, message_type: 1, content: 'Ligar amanhã', private: true },
  { id: 3, message_type: 1, content: 'Resposta', private: false },
];

const labels = [
  { id: 1, title: 'vip', color: '#ff0000' },
  { id: 2, title: 'cobranca', color: '#00ff00' },
];

const respondWith = (thread = {}, threadMessages = messages) => {
  WebmailAPI.getThread.mockResolvedValue({
    data: { thread: { ...baseThread, ...thread }, messages: threadMessages },
  });
};

const mountView = async (props = {}) => {
  const wrapper = mount(MailboxThreadView, {
    props: {
      accountId: 1,
      threadId: 42,
      folder: 'inbox',
      inboxId: 4,
      page: 2,
      query: 'pedido',
      labels,
      ...props,
    },
    global: {
      stubs: {
        RouterLink: RouterLinkStub,
        MailboxMessageCard,
        MailboxReplyComposer,
        MailboxLabelMenu,
        Dialog,
      },
    },
  });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, dataTest) => wrapper.find(`[data-test="${dataTest}"]`);

const listRouteOfProps = {
  name: 'webmail_dashboard',
  params: { accountId: 1 },
  query: { inbox_id: '4', page: '2', q: 'pedido' },
};

describe('MailboxThreadView', () => {
  beforeEach(() => {
    respondWith();
    WebmailAPI.bulkUpdate.mockResolvedValue({ data: {} });
    ConversationApi.markMessageRead.mockResolvedValue({ data: {} });
  });

  describe('reading', () => {
    it('shows the subject, labels, account and every message', async () => {
      const wrapper = await mountView();

      expect(WebmailAPI.getThread).toHaveBeenCalledWith(42);
      expect(find(wrapper, 'thread-subject').text()).toBe('Pedido 123');
      expect(find(wrapper, 'thread-inbox').exists()).toBe(true);
      expect(wrapper.text()).toContain('vip');
      expect(
        wrapper
          .findAll('[data-test^="card-"][data-expanded]')
          .map(card => card.attributes('data-test'))
      ).toEqual(['card-1', 'card-2', 'card-3']);
    });

    it('expands the last message and collapses the older ones', async () => {
      const wrapper = await mountView();

      expect(find(wrapper, 'card-1').attributes('data-expanded')).toBe('false');
      expect(find(wrapper, 'card-1').attributes('data-collapsible')).toBe(
        'true'
      );
      expect(find(wrapper, 'card-3').attributes('data-expanded')).toBe('true');
      expect(find(wrapper, 'card-3').attributes('data-collapsible')).toBe(
        'false'
      );

      await find(wrapper, 'card-1')
        .find('[data-test="card-toggle"]')
        .trigger('click');
      expect(find(wrapper, 'card-1').attributes('data-expanded')).toBe('true');
    });

    it('marks an unread thread as read when it opens', async () => {
      respondWith({ unread: true });
      const wrapper = await mountView();

      expect(ConversationApi.markMessageRead).toHaveBeenCalledWith({ id: 42 });
      expect(wrapper.emitted('read')).toEqual([[42]]);
    });

    it('does not mark threads that are already read', async () => {
      const wrapper = await mountView();

      expect(ConversationApi.markMessageRead).not.toHaveBeenCalled();
      expect(wrapper.emitted('read')).toBeUndefined();
    });

    it('shows an error and a way back when the thread cannot load', async () => {
      WebmailAPI.getThread.mockRejectedValue(new Error('offline'));
      const wrapper = await mountView();

      expect(find(wrapper, 'thread-error').text()).toContain(
        'WEBMAIL.THREAD.LOAD_ERROR'
      );
      await find(wrapper, 'thread-error').find('button').trigger('click');
      expect(router.push).toHaveBeenCalledWith(listRouteOfProps);
    });

    it('reloads quietly when the page reports a change', async () => {
      const wrapper = await mountView();
      respondWith({}, [...messages, { id: 4, message_type: 0 }]);

      await wrapper.setProps({ refreshToken: 1 });
      expect(find(wrapper, 'thread-loading').exists()).toBe(false);
      await flushPromises();

      expect(WebmailAPI.getThread).toHaveBeenCalledTimes(2);
      expect(find(wrapper, 'card-4').exists()).toBe(true);
    });
  });

  describe('toolbar', () => {
    it('goes back to the list it came from', async () => {
      const wrapper = await mountView();
      await find(wrapper, 'thread-back').trigger('click');

      expect(router.push).toHaveBeenCalledWith(listRouteOfProps);
    });

    it('archives the thread and goes back to the list', async () => {
      const wrapper = await mountView();
      expect(find(wrapper, 'thread-action-trash').exists()).toBe(true);
      expect(find(wrapper, 'thread-action-spam').exists()).toBe(true);

      await find(wrapper, 'thread-action-archive').trigger('click');
      await flushPromises();

      expect(WebmailAPI.bulkUpdate).toHaveBeenCalledWith({
        ids: [42],
        action: 'archive',
        labels: undefined,
      });
      expect(wrapper.emitted('changed')).toEqual([
        [{ action: 'archive', ids: [42] }],
      ]);
      expect(router.push).toHaveBeenCalledWith(listRouteOfProps);
    });

    it('stays on the thread when the action fails', async () => {
      WebmailAPI.bulkUpdate.mockRejectedValue(new Error('offline'));
      const wrapper = await mountView();
      await find(wrapper, 'thread-action-trash').trigger('click');
      await flushPromises();

      expect(useAlert).toHaveBeenCalledWith('WEBMAIL.ACTIONS.ERROR');
      expect(wrapper.emitted('changed')).toBeUndefined();
      expect(router.push).not.toHaveBeenCalled();
    });

    it('marks the thread as unread and goes back', async () => {
      const wrapper = await mountView();
      await find(wrapper, 'thread-unread').trigger('click');
      await flushPromises();

      expect(WebmailAPI.bulkUpdate).toHaveBeenCalledWith({
        ids: [42],
        action: 'unread',
        labels: undefined,
      });
      expect(wrapper.emitted('patch')).toEqual([
        [{ ids: [42], changes: { unread: true } }],
      ]);
      expect(router.push).toHaveBeenCalledWith(listRouteOfProps);
    });

    it('toggles the star without leaving the thread', async () => {
      const wrapper = await mountView();
      await find(wrapper, 'thread-star').trigger('click');
      await flushPromises();

      expect(WebmailAPI.bulkUpdate).toHaveBeenCalledWith({
        ids: [42],
        action: 'star',
        labels: undefined,
      });
      expect(find(wrapper, 'thread-star').attributes('aria-pressed')).toBe(
        'true'
      );
      expect(wrapper.emitted('patch')).toEqual([
        [{ ids: [42], changes: { starred: true } }],
      ]);
      expect(useAlert).not.toHaveBeenCalled();
      expect(router.push).not.toHaveBeenCalled();
    });

    it('adds and removes labels from the labels menu', async () => {
      const wrapper = await mountView();
      await find(wrapper, 'thread-labels').trigger('click');
      expect(find(wrapper, 'pick-vip').attributes('data-selected')).toBe(
        'true'
      );

      await find(wrapper, 'pick-cobranca').trigger('click');
      await flushPromises();
      expect(WebmailAPI.bulkUpdate).toHaveBeenLastCalledWith({
        ids: [42],
        action: 'add_labels',
        labels: ['cobranca'],
      });
      expect(wrapper.emitted('patch').at(-1)).toEqual([
        { ids: [42], changes: { labels: ['vip', 'cobranca'] } },
      ]);

      await find(wrapper, 'thread-labels').trigger('click');
      await find(wrapper, 'pick-vip').trigger('click');
      await flushPromises();
      expect(WebmailAPI.bulkUpdate).toHaveBeenLastCalledWith({
        ids: [42],
        action: 'remove_labels',
        labels: ['vip'],
      });
      expect(wrapper.emitted('patch').at(-1)).toEqual([
        { ids: [42], changes: { labels: ['cobranca'] } },
      ]);
    });

    it('has no button to open the thread as a conversation', async () => {
      const wrapper = await mountView();

      expect(find(wrapper, 'thread-open-conversation').exists()).toBe(false);
    });

    it('moves to the previous and next thread of the list', async () => {
      const wrapper = await mountView({
        threads: [{ id: 41 }, { id: 42 }, { id: 43 }],
      });

      await find(wrapper, 'thread-next').trigger('click');
      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_thread',
        params: { accountId: 1, folder: 'inbox', conversationId: 43 },
        query: { inbox_id: '4', page: '2', q: 'pedido' },
      });

      await find(wrapper, 'thread-previous').trigger('click');
      expect(router.push).toHaveBeenLastCalledWith(
        expect.objectContaining({
          params: expect.objectContaining({ conversationId: 41 }),
        })
      );
    });

    it('disables the arrows without neighbors', async () => {
      const wrapper = await mountView({ threads: [] });

      expect(find(wrapper, 'thread-previous').attributes('disabled')).toBe('');
      expect(find(wrapper, 'thread-next').attributes('disabled')).toBe('');
    });
  });

  describe('permanent delete', () => {
    it('is only offered in the trash to whoever can delete', async () => {
      respondWith({ mailbox_folder: 'trash', can_delete: false });
      const agentView = await mountView({ folder: 'trash' });
      expect(find(agentView, 'thread-action-restore').exists()).toBe(true);
      expect(find(agentView, 'thread-action-delete_forever').exists()).toBe(
        false
      );

      respondWith({ mailbox_folder: 'inbox', can_delete: true });
      const inboxView = await mountView();
      expect(find(inboxView, 'thread-action-delete_forever').exists()).toBe(
        false
      );
    });

    it('asks for confirmation and deletes the thread', async () => {
      respondWith({ mailbox_folder: 'trash', can_delete: true });
      WebmailAPI.deleteThread.mockResolvedValue({});
      const wrapper = await mountView({ folder: 'trash' });

      await find(wrapper, 'thread-action-delete_forever').trigger('click');
      expect(WebmailAPI.deleteThread).not.toHaveBeenCalled();
      expect(find(wrapper, 'delete-dialog').attributes('data-type')).toBe(
        'edit'
      );

      await find(wrapper, 'delete-confirm').trigger('click');
      await flushPromises();

      expect(WebmailAPI.deleteThread).toHaveBeenCalledWith(42);
      expect(WebmailAPI.bulkUpdate).not.toHaveBeenCalled();
      expect(useAlert).toHaveBeenCalledWith('WEBMAIL.DELETE.SUCCESS');
      expect(wrapper.emitted('changed')).toEqual([
        [{ action: 'delete_forever', ids: [42] }],
      ]);
      expect(router.push).toHaveBeenCalledWith({
        name: 'webmail_folder',
        params: { accountId: 1, folder: 'trash' },
        query: { inbox_id: '4', page: '2', q: 'pedido' },
      });
    });

    it('keeps the thread when the delete fails', async () => {
      respondWith({ mailbox_folder: 'trash', can_delete: true });
      WebmailAPI.deleteThread.mockRejectedValue({
        response: { status: 404, data: { error: 'Not Found' } },
      });
      const wrapper = await mountView({ folder: 'trash' });

      await find(wrapper, 'thread-action-delete_forever').trigger('click');
      await find(wrapper, 'delete-confirm').trigger('click');
      await flushPromises();

      expect(useAlert).toHaveBeenCalledWith('WEBMAIL.DELETE.ERROR');
      expect(router.push).not.toHaveBeenCalled();
    });
  });

  describe('failed messages', () => {
    const failedMessages = [
      { id: 1, message_type: 0, content: 'Olá', private: false },
      {
        id: 5,
        message_type: 1,
        content: 'Teste',
        private: false,
        status: 'failed',
        content_attributes: { external_error: 'SMTP is not configured' },
      },
    ];

    it('asks the server to send the message again and refreshes it', async () => {
      respondWith({}, failedMessages);
      MessageApi.retry.mockResolvedValue({ data: {} });
      const wrapper = await mountView();
      WebmailAPI.getThread.mockClear();

      await wrapper
        .find('[data-test="card-5"] [data-test="card-retry"]')
        .trigger('click');
      await flushPromises();

      expect(MessageApi.retry).toHaveBeenCalledWith(42, 5);
      expect(useAlert).toHaveBeenCalledWith('WEBMAIL.THREAD.RETRY_QUEUED');
      expect(WebmailAPI.getThread).toHaveBeenCalledWith(42);
      expect(find(wrapper, 'card-5').attributes('data-retrying')).toBe('false');
    });

    it('shows the status as sent while the server works on it', async () => {
      respondWith({}, failedMessages);
      MessageApi.retry.mockResolvedValue({ data: {} });
      const wrapper = await mountView();
      WebmailAPI.getThread.mockReturnValue(new Promise(() => {}));

      await wrapper
        .find('[data-test="card-5"] [data-test="card-retry"]')
        .trigger('click');
      await flushPromises();

      expect(find(wrapper, 'card-5').attributes('data-status')).toBe('sent');
    });

    it('tells the user when the retry could not be requested', async () => {
      respondWith({}, failedMessages);
      MessageApi.retry.mockRejectedValue(new Error('network'));
      const wrapper = await mountView();

      await wrapper
        .find('[data-test="card-5"] [data-test="card-retry"]')
        .trigger('click');
      await flushPromises();

      expect(useAlert).toHaveBeenCalledWith('WEBMAIL.THREAD.RETRY_ERROR');
      expect(find(wrapper, 'card-5').attributes('data-status')).toBe('failed');
      expect(find(wrapper, 'card-5').attributes('data-retrying')).toBe('false');
    });
  });

  describe('replies', () => {
    it('replies to the latest message that is not a note', async () => {
      const wrapper = await mountView();
      expect(find(wrapper, 'reply-composer').exists()).toBe(false);

      await find(wrapper, 'thread-reply_all').trigger('click');

      const composer = find(wrapper, 'reply-composer');
      expect(composer.attributes('data-mode')).toBe('reply_all');
      expect(composer.attributes('data-message')).toBe('3');
      expect(find(wrapper, 'thread-reply-buttons').exists()).toBe(false);
    });

    it('forwards the message chosen on its card', async () => {
      const wrapper = await mountView();
      await find(wrapper, 'card-1')
        .find('[data-test="card-forward"]')
        .trigger('click');

      const composer = find(wrapper, 'reply-composer');
      expect(composer.attributes('data-mode')).toBe('forward');
      expect(composer.attributes('data-message')).toBe('1');
    });

    it('reloads the thread after the reply is sent', async () => {
      const wrapper = await mountView();
      await find(wrapper, 'thread-reply').trigger('click');
      await find(wrapper, 'composer-sent').trigger('click');
      await flushPromises();

      expect(WebmailAPI.getThread).toHaveBeenCalledTimes(2);
      expect(wrapper.emitted('changed')).toEqual([
        [{ action: 'reply', ids: [42] }],
      ]);
      expect(find(wrapper, 'reply-composer').exists()).toBe(false);
    });

    it('continues a saved reply draft', async () => {
      WebmailAPI.getDraft.mockResolvedValue({
        data: { id: 9, mode: 'forward', forwarded_message_id: 1 },
      });
      const wrapper = await mountView({ draftId: 9, folder: 'drafts' });

      expect(WebmailAPI.getDraft).toHaveBeenCalledWith(9);
      const composer = find(wrapper, 'reply-composer');
      expect(composer.attributes('data-draft')).toBe('9');
      expect(composer.attributes('data-mode')).toBe('forward');
      expect(composer.attributes('data-message')).toBe('1');

      await find(wrapper, 'composer-close').trigger('click');
      expect(router.replace).toHaveBeenCalledWith({
        name: 'webmail_thread',
        params: { accountId: 1, folder: 'drafts', conversationId: 42 },
        query: { inbox_id: '4', page: '2', q: 'pedido' },
      });
    });

    it('starts the answer asked by the address only once', async () => {
      const wrapper = await mountView({
        replyMode: 'forward',
        replyMessageId: 1,
      });

      const composer = find(wrapper, 'reply-composer');
      expect(composer.attributes('data-mode')).toBe('forward');
      expect(composer.attributes('data-message')).toBe('1');
      expect(router.replace).toHaveBeenCalledExactlyOnceWith({
        name: 'webmail_thread',
        params: { accountId: 1, folder: 'inbox', conversationId: 42 },
        query: { inbox_id: '4', page: '2', q: 'pedido' },
      });
    });

    it('tells when a draft cannot be opened', async () => {
      WebmailAPI.getDraft.mockRejectedValue(new Error('offline'));
      const wrapper = await mountView({ draftId: 9 });

      expect(useAlert).toHaveBeenCalledWith(
        'WEBMAIL.COMPOSER.DRAFT_LOAD_ERROR'
      );
      expect(find(wrapper, 'reply-composer').exists()).toBe(false);
      expect(router.replace).toHaveBeenCalled();
    });

    it('offers no reply buttons when the thread only has notes', async () => {
      respondWith({}, [{ id: 7, private: true, content: 'Nota' }]);
      const wrapper = await mountView();

      expect(find(wrapper, 'thread-reply-buttons').exists()).toBe(false);
    });
  });

  describe('with a limited role', () => {
    it('offers no answer to a role that only reads', async () => {
      denied.add('conversation_reply');
      const wrapper = await mountView();

      expect(find(wrapper, 'thread-reply-buttons').exists()).toBe(false);
      expect(find(wrapper, 'thread-labels').exists()).toBe(true);
    });

    it('leaves only what is personal without permission to change', async () => {
      denied.add('conversation_update');
      const wrapper = await mountView();

      expect(wrapper.findAll('[data-test^="thread-action-"]')).toHaveLength(0);
      expect(find(wrapper, 'thread-labels').exists()).toBe(false);
      expect(find(wrapper, 'thread-unread').exists()).toBe(true);
      expect(find(wrapper, 'thread-star').exists()).toBe(true);
      expect(find(wrapper, 'thread-reply-buttons').exists()).toBe(true);
    });
  });
});
