import {
  ACTION_ICONS,
  LABEL_ACTIONS,
  MAILBOX_FOLDERS,
  WEBMAIL_ROUTE_NAMES,
  actionLabelKey,
  apiFolderFor,
  buildListQuery,
  composeRoute,
  folderActions,
  getMailboxContext,
  listRoute,
  neighborThreadIds,
  remoteMessageRoute,
  replyRoute,
  threadActions,
  threadRoute,
  webmailInboxRoute,
  webmailThreadRoute,
} from '../folders';

describe('webmail folder helpers', () => {
  describe('getMailboxContext', () => {
    it('defaults to the inbox folder on the dashboard route', () => {
      expect(
        getMailboxContext({ params: { accountId: '1' }, query: {} })
      ).toEqual({
        folder: 'inbox',
        label: null,
        threadId: null,
        inboxId: null,
        page: 1,
        query: '',
        draftId: null,
        remoteFolderId: null,
        remoteMessageId: null,
        replyMode: null,
        replyMessageId: null,
      });
    });

    it('reads folder, thread and query values', () => {
      const context = getMailboxContext({
        params: { folder: 'sent', conversationId: '42' },
        query: { inbox_id: '7', page: '3', q: '  boleto ', draft: '9' },
      });
      expect(context).toEqual({
        folder: 'sent',
        label: null,
        threadId: 42,
        inboxId: 7,
        page: 3,
        query: 'boleto',
        draftId: 9,
        remoteFolderId: null,
        remoteMessageId: null,
        replyMode: null,
        replyMessageId: null,
      });
    });

    it('uses the label instead of a folder on label routes', () => {
      const context = getMailboxContext({ params: { label: 'billing' } });
      expect(context.folder).toBeNull();
      expect(context.label).toBe('billing');
    });

    it('ignores invalid folders and numbers', () => {
      const context = getMailboxContext({
        params: { folder: 'unknown', conversationId: 'abc' },
        query: { inbox_id: '-1', page: '0' },
      });
      expect(context.folder).toBe('inbox');
      expect(context.threadId).toBeNull();
      expect(context.inboxId).toBeNull();
      expect(context.page).toBe(1);
    });
  });

  it('maps label views to the "all" API folder', () => {
    expect(apiFolderFor({ label: 'vip' })).toBe('all');
    expect(apiFolderFor({ folder: 'spam' })).toBe('spam');
    expect(apiFolderFor({})).toBe('inbox');
  });

  it('builds list queries without empty values', () => {
    expect(buildListQuery({ inboxId: 3, page: 1, query: '' })).toEqual({
      inbox_id: '3',
    });
    expect(buildListQuery({ page: 2, query: 'nota' })).toEqual({
      page: '2',
      q: 'nota',
    });
  });

  describe('listRoute', () => {
    it('uses the dashboard route for the inbox folder', () => {
      expect(listRoute({ accountId: 1, folder: 'inbox', inboxId: 4 })).toEqual({
        name: 'webmail_dashboard',
        params: { accountId: 1 },
        query: { inbox_id: '4' },
      });
    });

    it('uses the folder route for other folders', () => {
      expect(listRoute({ accountId: 1, folder: 'trash', page: 2 })).toEqual({
        name: 'webmail_folder',
        params: { accountId: 1, folder: 'trash' },
        query: { page: '2' },
      });
    });

    it('uses the label route when a label is selected', () => {
      expect(listRoute({ accountId: 1, label: 'vip', query: 'x' })).toEqual({
        name: 'webmail_label',
        params: { accountId: 1, label: 'vip' },
        query: { q: 'x' },
      });
    });
  });

  describe('threadRoute', () => {
    it('keeps the list context in the query', () => {
      expect(
        threadRoute({
          accountId: 1,
          folder: 'archived',
          threadId: 12,
          inboxId: 2,
          page: 3,
        })
      ).toEqual({
        name: 'webmail_thread',
        params: { accountId: 1, folder: 'archived', conversationId: 12 },
        query: { inbox_id: '2', page: '3' },
      });
    });

    it('opens label threads and drafts', () => {
      expect(
        threadRoute({ accountId: 1, label: 'vip', threadId: 5, draftId: 8 })
      ).toEqual({
        name: 'webmail_label_thread',
        params: { accountId: 1, label: 'vip', conversationId: 5 },
        query: { draft: '8' },
      });
    });
  });

  describe('webmail redirects', () => {
    it('opens an email conversation as a Webmail thread', () => {
      expect(
        webmailThreadRoute({ accountId: 1, conversationId: 12, inboxId: 3 })
      ).toEqual({
        name: 'webmail_thread',
        params: { accountId: 1, folder: 'inbox', conversationId: '12' },
        query: { inbox_id: '3' },
      });
      expect(
        webmailThreadRoute({ accountId: 1, conversationId: 12 }).query
      ).toEqual({});
    });

    it('opens a conversation already answering one of its messages', () => {
      const route = replyRoute({
        accountId: 1,
        conversationId: 12,
        inboxId: 3,
        mode: 'forward',
        messageId: 80,
      });

      expect(route).toEqual({
        name: 'webmail_thread',
        params: { accountId: 1, folder: 'inbox', conversationId: '12' },
        query: { inbox_id: '3', reply: 'forward', message: '80' },
      });
      expect(getMailboxContext(route)).toMatchObject({
        replyMode: 'forward',
        replyMessageId: 80,
      });
      expect(
        getMailboxContext({ query: { reply: 'delete' } }).replyMode
      ).toBeNull();
    });

    it('addresses the folders of the provider', () => {
      const place = {
        accountId: 1,
        remoteFolderId: 'abc',
        inboxId: 3,
        page: 2,
        query: 'nota',
      };
      const query = { inbox_id: '3', page: '2', q: 'nota' };

      expect(listRoute(place)).toEqual({
        name: 'webmail_remote_folder',
        params: { accountId: 1, remoteFolderId: 'abc' },
        query,
      });
      const message = remoteMessageRoute({ ...place, remoteMessageId: '9-4' });
      expect(message).toEqual({
        name: 'webmail_remote_message',
        params: { accountId: 1, remoteFolderId: 'abc', remoteMessageId: '9-4' },
        query,
      });
      expect(getMailboxContext(message)).toMatchObject({
        folder: null,
        remoteFolderId: 'abc',
        remoteMessageId: '9-4',
      });
    });

    it('opens an email inbox as its Webmail mailbox', () => {
      expect(webmailInboxRoute({ accountId: 1, inboxId: 3 })).toEqual({
        name: 'webmail_folder',
        params: { accountId: 1, folder: 'inbox' },
        query: { inbox_id: '3' },
      });
    });
  });

  describe('folderActions', () => {
    it('offers archive and trash in the inbox', () => {
      const actions = folderActions({ folder: 'inbox' });
      expect(actions.primary).toEqual(['archive', 'trash']);
      expect(actions.more).toContain('spam');
    });

    it('offers "move to inbox" in archived', () => {
      expect(folderActions({ folder: 'archived' }).primary).toEqual([
        'unarchive',
        'trash',
      ]);
    });

    it('offers "not spam" in spam and restore in trash', () => {
      expect(folderActions({ folder: 'spam' }).primary).toContain('not_spam');
      expect(folderActions({ folder: 'spam' }).more).not.toContain('spam');
      expect(folderActions({ folder: 'trash' }).primary).toEqual(['restore']);
    });

    it('uses label actions for label views', () => {
      expect(folderActions({ label: 'vip' }).primary).toEqual([
        'archive',
        'trash',
      ]);
    });
  });

  describe('threadActions', () => {
    it('depends on the current state of the thread', () => {
      expect(threadActions({ status: 'open' })).toEqual([
        'archive',
        'trash',
        'spam',
      ]);
      expect(threadActions({ status: 'resolved' })).toEqual([
        'unarchive',
        'trash',
        'spam',
      ]);
      expect(threadActions({ mailbox_folder: 'spam' })).toEqual([
        'not_spam',
        'trash',
      ]);
      expect(threadActions({ mailbox_folder: 'trash' })).toEqual(['restore']);
      expect(
        threadActions({ mailbox_folder: 'trash', can_delete: true })
      ).toEqual(['restore', 'delete_forever']);
    });
  });

  it('builds the compose route with the account and draft', () => {
    expect(composeRoute({ accountId: 1 })).toEqual({
      name: 'webmail_compose',
      params: { accountId: 1 },
      query: {},
    });
    expect(composeRoute({ accountId: 1, inboxId: 4, draftId: 9 })).toEqual({
      name: 'webmail_compose',
      params: { accountId: 1 },
      query: { inbox_id: '4', draft: '9' },
    });
  });

  it('finds the previous and next thread of the loaded page', () => {
    const threads = [{ id: 5 }, { id: 8 }, { id: 2 }];
    expect(neighborThreadIds(threads, 8)).toEqual({ previousId: 5, nextId: 2 });
    expect(neighborThreadIds(threads, '5')).toEqual({
      previousId: null,
      nextId: 8,
    });
    expect(neighborThreadIds(threads, 99)).toEqual({
      previousId: null,
      nextId: null,
    });
  });

  it('has an icon and an i18n key for every folder and thread action', () => {
    const folderOptions = [
      ...MAILBOX_FOLDERS.map(folder => ({ folder })),
      { label: 'vip' },
    ];
    const actions = new Set(
      folderOptions.flatMap(options => {
        const { primary, more } = folderActions(options);
        return [...primary, ...more];
      })
    );
    threadActions({ mailbox_folder: 'trash', can_delete: true }).forEach(
      action => actions.add(action)
    );

    actions.forEach(action => {
      expect(ACTION_ICONS[action]).toBeTruthy();
    });
    expect(actionLabelKey('not_spam')).toBe('WEBMAIL.ACTIONS.NOT_SPAM');
    expect(LABEL_ACTIONS).toEqual(['add_labels', 'remove_labels']);
  });

  it('lists every webmail route name including the classic view', () => {
    expect(WEBMAIL_ROUTE_NAMES).toContain('webmail_dashboard');
    expect(WEBMAIL_ROUTE_NAMES).toContain('webmail_compose');
    expect(WEBMAIL_ROUTE_NAMES).toContain('webmail_conversation');
    expect(MAILBOX_FOLDERS).toContain('drafts');
  });
});
