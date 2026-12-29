/* global axios */
import ApiClient from './ApiClient';

// Drops empty values so the server only sees the filters that are in use.
export const compactParams = params =>
  Object.fromEntries(
    Object.entries(params).filter(
      ([, value]) => value !== undefined && value !== null && value !== ''
    )
  );

const appendList = (formData, key, values = []) => {
  values.forEach(value => formData.append(`${key}[]`, value));
};

// Files go as multipart; everything else is plain JSON.
export const buildComposePayload = ({
  inboxId,
  toEmails = [],
  ccEmails = [],
  bccEmails = [],
  subject = '',
  content = '',
  files = [],
  draftId,
}) => {
  if (!files.length) {
    return compactParams({
      inbox_id: inboxId,
      to_emails: toEmails,
      cc_emails: ccEmails,
      bcc_emails: bccEmails,
      subject,
      content,
      draft_id: draftId,
    });
  }

  const payload = new FormData();
  if (inboxId) payload.append('inbox_id', inboxId);
  appendList(payload, 'to_emails', toEmails);
  appendList(payload, 'cc_emails', ccEmails);
  appendList(payload, 'bcc_emails', bccEmails);
  payload.append('subject', subject);
  payload.append('content', content);
  files.forEach(file => payload.append('attachments[]', file));
  if (draftId) payload.append('draft_id', draftId);
  return payload;
};

// Keys left undefined are not sent, so an update only touches what changed.
// A null inbox clears the sending account of the draft.
export const buildDraftPayload = ({
  mode,
  inboxId,
  conversationId,
  forwardedMessageId,
  toEmails,
  ccEmails,
  bccEmails,
  subject,
  content,
}) => {
  const payload = {
    mode,
    inbox_id: inboxId === undefined ? undefined : inboxId || null,
    conversation_id: conversationId,
    forwarded_message_id: forwardedMessageId,
    to_emails: toEmails,
    cc_emails: ccEmails,
    bcc_emails: bccEmails,
    subject,
    content,
  };
  return Object.fromEntries(
    Object.entries(payload).filter(([, value]) => value !== undefined)
  );
};

class WebmailAPI extends ApiClient {
  constructor() {
    super('webmail', { accountScoped: true });
  }

  getAccounts() {
    return axios.get(`${this.url}/accounts`);
  }

  getFolders({ inboxId } = {}) {
    return axios.get(`${this.url}/folders`, {
      params: compactParams({ inbox_id: inboxId }),
    });
  }

  getThreads({ folder, inboxId, label, query, page } = {}) {
    return axios.get(`${this.url}/threads`, {
      params: compactParams({
        folder,
        inbox_id: inboxId,
        label,
        q: query,
        page,
      }),
    });
  }

  getThread(id) {
    return axios.get(`${this.url}/threads/${id}`);
  }

  // Folders and emails read straight from the email provider. Counting takes
  // several seconds, so it is a request of its own.
  getRemoteFolders({ inboxId, counts } = {}) {
    return axios.get(`${this.url}/remote_folders`, {
      params: compactParams({ inbox_id: inboxId, counts }),
    });
  }

  getRemoteMessages({ inboxId, folderId, page, query } = {}) {
    return axios.get(`${this.url}/remote_folders/${folderId}/messages`, {
      params: compactParams({ inbox_id: inboxId, page, q: query }),
    });
  }

  getRemoteMessage({ inboxId, folderId, messageId }) {
    return axios.get(this.remoteMessageUrl({ folderId, messageId }), {
      params: { inbox_id: inboxId },
    });
  }

  downloadRemoteAttachment({ inboxId, folderId, messageId, index }) {
    return axios.get(
      `${this.remoteMessageUrl({ folderId, messageId })}/attachments/${index}`,
      { params: { inbox_id: inboxId }, responseType: 'blob' }
    );
  }

  // Brings the email into a conversation, where it can be answered.
  openRemoteConversation({ inboxId, folderId, messageId }) {
    return axios.post(
      `${this.remoteMessageUrl({ folderId, messageId })}/conversation`,
      { inbox_id: inboxId }
    );
  }

  remoteMessageUrl({ folderId, messageId }) {
    return `${this.url}/remote_folders/${folderId}/messages/${messageId}`;
  }

  bulkUpdate({ ids, action, labels }) {
    return axios.post(
      `${this.url}/threads/bulk`,
      compactParams({ ids, action, labels })
    );
  }

  deleteThread(id) {
    return axios.delete(`${this.url}/threads/${id}`);
  }

  compose(data) {
    return axios.post(`${this.url}/compose`, buildComposePayload(data));
  }

  getDrafts({ inboxId, conversationId, page } = {}) {
    return axios.get(`${this.url}/drafts`, {
      params: compactParams({
        inbox_id: inboxId,
        conversation_id: conversationId,
        page,
      }),
    });
  }

  getDraft(id) {
    return axios.get(`${this.url}/drafts/${id}`);
  }

  createDraft(data) {
    return axios.post(`${this.url}/drafts`, buildDraftPayload(data));
  }

  updateDraft(id, data) {
    return axios.patch(`${this.url}/drafts/${id}`, buildDraftPayload(data));
  }

  deleteDraft(id) {
    return axios.delete(`${this.url}/drafts/${id}`);
  }
}

export default new WebmailAPI();
