// Helpers for the message cards of the mailbox read view. Messages come from
// the Webmail thread API in snake_case.
import { getFileInfo, sanitizeTextForRender } from '@chatwoot/utils';
import MessageFormatter from 'shared/helpers/MessageFormatter';
import { parseEmailList } from './recipients';
import { truncateSnippet } from './threadFormat';

export const MESSAGE_TYPE = { INCOMING: 0, OUTGOING: 1 };

const SUMMARY_LENGTH = 120;

const emailMetaOf = message => message?.content_attributes?.email || {};

const firstPresent = (...lists) =>
  lists.map(parseEmailList).find(list => list.length) || [];

const normalize = email =>
  String(email || '')
    .trim()
    .toLowerCase();

export const isOutgoingMessage = message =>
  message?.message_type === MESSAGE_TYPE.OUTGOING;

export const isPrivateNote = message => Boolean(message?.private);

export const isFailedMessage = message => message?.status === 'failed';

// Same rules as components-next/message/bubbles/Email/Index.vue: the email
// text/html goes through the safe EmailBody renderer; an outgoing message
// written in Chatwoot without email content is markdown, rendered like
// FormattedContent (and sanitized by v-dompurify-html in the template).
export const buildMessageBody = (message = {}) => {
  const email = emailMetaOf(message);
  const content = message.content || '';
  const text = sanitizeTextForRender(email.text_content?.full ?? content);
  const hasEmailContent = Boolean(
    email.text_content?.full || email.html_content?.full
  );
  const useFormattedContent =
    isOutgoingMessage(message) && Boolean(content) && !hasEmailContent;

  return {
    html: email.html_content?.full || text,
    text,
    // Real HTML emails are shown on a light sheet; plain text follows the theme.
    hasHtml: Boolean(email.html_content?.full),
    isForwarded: Boolean(message.content_attributes?.forwarded_message_id),
    formattedHtml: useFormattedContent
      ? new MessageFormatter(content).formattedMessage
      : '',
  };
};

// Internal notes are markdown written by agents.
export const buildNoteHtml = (message = {}) =>
  new MessageFormatter(message.content || '').formattedMessage;

export const messageSummary = (message = {}) => {
  const email = emailMetaOf(message);
  return truncateSnippet(
    message.content || email.text_content?.reply || email.text_content?.full,
    SUMMARY_LENGTH
  );
};

export const messageSender = (message = {}, thread = {}) => {
  const sender = message.sender || {};
  const contact = thread.contact || {};

  if (isPrivateNote(message) || isOutgoingMessage(message)) {
    return {
      name: sender.available_name || sender.name || thread.inbox_name || '',
      email: isPrivateNote(message) ? '' : thread.inbox_email || '',
      avatarUrl: sender.thumbnail || sender.avatar_url || '',
    };
  }

  const email =
    parseEmailList(emailMetaOf(message).from)[0] ||
    sender.email ||
    contact.email ||
    '';
  return {
    name: sender.name || contact.name || email,
    email,
    avatarUrl: sender.thumbnail || contact.thumbnail || '',
  };
};

export const messageRecipients = (message = {}, thread = {}) => {
  const attributes = message.content_attributes || {};
  const email = emailMetaOf(message);

  if (isOutgoingMessage(message)) {
    return {
      to: firstPresent(attributes.to_emails, email.to, thread.contact?.email),
      cc: firstPresent(attributes.cc_emails, email.cc),
      bcc: firstPresent(attributes.bcc_emails, email.bcc),
    };
  }

  return {
    to: firstPresent(email.to, thread.inbox_email),
    cc: parseEmailList(email.cc),
    bcc: [],
  };
};

// "ana@x.com, mim": our own inbox address reads as "me".
export const formatAddressList = (
  emails = [],
  { ownEmails = [], meLabel = 'me' } = {}
) => {
  const own = new Set(parseEmailList(ownEmails).map(normalize));
  return parseEmailList(emails)
    .map(email => (own.has(normalize(email)) ? meLabel : email))
    .join(', ');
};

export const attachmentName = (attachment = {}) => {
  const { base, type } = getFileInfo(attachment.data_url || '');
  return type ? `${base}.${type}` : base;
};

export const splitAttachments = (attachments = []) => {
  const items = (Array.isArray(attachments) ? attachments : []).map(
    attachment => ({
      id: attachment.id,
      name: attachmentName(attachment),
      url: attachment.data_url,
      thumbUrl: attachment.thumb_url || attachment.data_url,
      isImage: attachment.file_type === 'image',
    })
  );
  return {
    images: items.filter(item => item.isImage),
    files: items.filter(item => !item.isImage),
  };
};
