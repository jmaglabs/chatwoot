import webmailAPI, {
  buildComposePayload,
  buildDraftPayload,
  compactParams,
} from '../webmail';
import ApiClient from '../ApiClient';

describe('#WebmailAPI', () => {
  it('creates an account scoped client', () => {
    expect(webmailAPI).toBeInstanceOf(ApiClient);
    expect(webmailAPI.options.accountScoped).toBe(true);
  });

  describe('API calls', () => {
    const originalAxios = window.axios;
    const axiosMock = {
      post: vi.fn(() => Promise.resolve()),
      get: vi.fn(() => Promise.resolve()),
      patch: vi.fn(() => Promise.resolve()),
      delete: vi.fn(() => Promise.resolve()),
    };

    beforeEach(() => {
      window.axios = axiosMock;
      Object.values(axiosMock).forEach(mock => mock.mockClear());
    });

    afterEach(() => {
      window.axios = originalAxios;
    });

    it('#getAccounts', () => {
      webmailAPI.getAccounts();
      expect(axiosMock.get).toHaveBeenCalledWith('/api/v1/webmail/accounts');
    });

    it('#getFolders sends the selected account only when present', () => {
      webmailAPI.getFolders({ inboxId: 4 });
      expect(axiosMock.get).toHaveBeenCalledWith('/api/v1/webmail/folders', {
        params: { inbox_id: 4 },
      });

      webmailAPI.getFolders();
      expect(axiosMock.get).toHaveBeenLastCalledWith(
        '/api/v1/webmail/folders',
        { params: {} }
      );
    });

    it('#getThreads maps the filters to query params', () => {
      webmailAPI.getThreads({
        folder: 'inbox',
        inboxId: 2,
        label: '',
        query: 'invoice',
        page: 3,
      });
      expect(axiosMock.get).toHaveBeenCalledWith('/api/v1/webmail/threads', {
        params: { folder: 'inbox', inbox_id: 2, q: 'invoice', page: 3 },
      });
    });

    it('#getThread', () => {
      webmailAPI.getThread(12);
      expect(axiosMock.get).toHaveBeenCalledWith('/api/v1/webmail/threads/12');
    });

    it('#getRemoteFolders asks for the counts only when told', () => {
      const url = '/api/v1/webmail/remote_folders';
      webmailAPI.getRemoteFolders({ inboxId: 4 });
      expect(axiosMock.get).toHaveBeenLastCalledWith(url, {
        params: { inbox_id: 4 },
      });

      webmailAPI.getRemoteFolders({ inboxId: 4, counts: true });
      expect(axiosMock.get).toHaveBeenLastCalledWith(url, {
        params: { inbox_id: 4, counts: true },
      });
    });

    it('reads the emails of a folder of the provider', () => {
      const url = '/api/v1/webmail/remote_folders/abc/messages';
      const target = { inboxId: 4, folderId: 'abc', messageId: '9-31' };

      webmailAPI.getRemoteMessages({ ...target, page: 2, query: 'nota' });
      expect(axiosMock.get).toHaveBeenLastCalledWith(url, {
        params: { inbox_id: 4, page: 2, q: 'nota' },
      });

      webmailAPI.getRemoteMessage(target);
      expect(axiosMock.get).toHaveBeenLastCalledWith(`${url}/9-31`, {
        params: { inbox_id: 4 },
      });

      webmailAPI.downloadRemoteAttachment({ ...target, index: 0 });
      expect(axiosMock.get).toHaveBeenLastCalledWith(
        `${url}/9-31/attachments/0`,
        { params: { inbox_id: 4 }, responseType: 'blob' }
      );

      webmailAPI.openRemoteConversation(target);
      expect(axiosMock.post).toHaveBeenLastCalledWith(
        `${url}/9-31/conversation`,
        { inbox_id: 4 }
      );
    });

    it('#bulkUpdate', () => {
      webmailAPI.bulkUpdate({
        ids: [1, 2],
        action: 'add_labels',
        labels: ['billing'],
      });
      expect(axiosMock.post).toHaveBeenCalledWith(
        '/api/v1/webmail/threads/bulk',
        { ids: [1, 2], action: 'add_labels', labels: ['billing'] }
      );
    });

    it('#deleteThread', () => {
      webmailAPI.deleteThread(7);
      expect(axiosMock.delete).toHaveBeenCalledWith(
        '/api/v1/webmail/threads/7'
      );
    });

    it('#compose posts JSON when there are no files', () => {
      webmailAPI.compose({
        inboxId: 1,
        toEmails: ['ana@example.com'],
        subject: 'Hi',
        content: 'Hello',
      });
      expect(axiosMock.post).toHaveBeenCalledWith('/api/v1/webmail/compose', {
        inbox_id: 1,
        to_emails: ['ana@example.com'],
        cc_emails: [],
        bcc_emails: [],
        subject: 'Hi',
        content: 'Hello',
      });
    });

    it('#getDrafts', () => {
      webmailAPI.getDrafts({ inboxId: 3, page: 2 });
      expect(axiosMock.get).toHaveBeenCalledWith('/api/v1/webmail/drafts', {
        params: { inbox_id: 3, page: 2 },
      });
    });

    it('#getDraft', () => {
      webmailAPI.getDraft(5);
      expect(axiosMock.get).toHaveBeenCalledWith('/api/v1/webmail/drafts/5');
    });

    it('#createDraft', () => {
      webmailAPI.createDraft({ mode: 'new', subject: 'Plan', inboxId: null });
      expect(axiosMock.post).toHaveBeenCalledWith('/api/v1/webmail/drafts', {
        mode: 'new',
        subject: 'Plan',
        inbox_id: null,
      });
    });

    it('#updateDraft', () => {
      webmailAPI.updateDraft(5, { content: 'Body' });
      expect(axiosMock.patch).toHaveBeenCalledWith('/api/v1/webmail/drafts/5', {
        content: 'Body',
      });
    });

    it('#deleteDraft', () => {
      webmailAPI.deleteDraft(5);
      expect(axiosMock.delete).toHaveBeenCalledWith('/api/v1/webmail/drafts/5');
    });
  });

  describe('payload builders', () => {
    it('compactParams keeps zero and false but drops blanks', () => {
      expect(
        compactParams({ a: 0, b: false, c: '', d: null, e: undefined })
      ).toEqual({ a: 0, b: false });
    });

    it('buildComposePayload uses multipart when files are attached', () => {
      const file = new File(['x'], 'notes.txt', { type: 'text/plain' });
      const payload = buildComposePayload({
        inboxId: 2,
        toEmails: ['ana@example.com', 'bia@example.com'],
        ccEmails: ['cc@example.com'],
        subject: 'Report',
        content: 'See attached',
        files: [file, 'signed-blob-id'],
        draftId: 9,
      });

      expect(payload).toBeInstanceOf(FormData);
      expect(payload.get('inbox_id')).toBe('2');
      expect(payload.getAll('to_emails[]')).toEqual([
        'ana@example.com',
        'bia@example.com',
      ]);
      expect(payload.getAll('cc_emails[]')).toEqual(['cc@example.com']);
      expect(payload.getAll('bcc_emails[]')).toEqual([]);
      expect(payload.getAll('attachments[]')).toHaveLength(2);
      expect(payload.get('attachments[]')).toBeInstanceOf(File);
      expect(payload.get('draft_id')).toBe('9');
    });

    it('buildDraftPayload only sends the keys that were given', () => {
      expect(buildDraftPayload({ subject: 'Hi' })).toEqual({ subject: 'Hi' });
      expect(buildDraftPayload({ inboxId: 0 })).toEqual({ inbox_id: null });
      expect(
        buildDraftPayload({
          mode: 'reply_all',
          inboxId: 4,
          conversationId: 10,
          forwardedMessageId: null,
          toEmails: ['a@example.com'],
          ccEmails: [],
          bccEmails: [],
          content: 'Draft',
        })
      ).toEqual({
        mode: 'reply_all',
        inbox_id: 4,
        conversation_id: 10,
        forwarded_message_id: null,
        to_emails: ['a@example.com'],
        cc_emails: [],
        bcc_emails: [],
        content: 'Draft',
      });
    });
  });
});
