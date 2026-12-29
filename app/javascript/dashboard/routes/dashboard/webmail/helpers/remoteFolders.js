// Folders and emails read straight from the email provider.
import { formatFullDate, formatListDate } from './threadFormat';

export const REMOTE_FOLDER_ICONS = {
  inbox: 'i-lucide-inbox',
  drafts: 'i-lucide-file-pen-line',
  sent: 'i-lucide-send',
  archive: 'i-lucide-archive',
  junk: 'i-lucide-shield-alert',
  trash: 'i-lucide-trash-2',
};

const OTHER_FOLDER_ICON = 'i-lucide-folder';

// Folders where the emails are from the account itself: rows show who they
// were written to.
const RECIPIENT_ROLES = ['sent', 'drafts'];

const LEVEL_INDENT_REM = 0.75;
// Deeper folders keep this indent, so their names still fit.
const MAX_INDENT_LEVEL = 4;

export const remoteFolderIcon = folder =>
  REMOTE_FOLDER_ICONS[folder?.role] || OTHER_FOLDER_ICON;

// The special folders come in the language of the provider account; here they
// follow the language of the person. The others keep the name they were given.
export const remoteFolderName = (folder, t) => {
  if (!folder) return '';
  return folder.role
    ? t(`WEBMAIL.REMOTE.ROLES.${folder.role.toUpperCase()}`)
    : folder.name;
};

// Nobody "receives" drafts: what matters there is how many are waiting.
export const remoteFolderCount = folder =>
  (folder.role === 'drafts' ? folder.total_count : folder.unread_count) || 0;

export const remoteFolderIndent = folder =>
  `${0.5 + Math.min(folder.level, MAX_INDENT_LEVEL) * LEVEL_INDENT_REM}rem`;

const personName = person => person?.name || person?.email || '';

// Same shape as buildThreadRow, for MailboxThreadRow.
export const buildRemoteRow = (
  message,
  { folder = null, locale = 'en', now, yesterdayLabel } = {}
) => {
  const isRecipient =
    RECIPIENT_ROLES.includes(folder?.role) && message.to.length > 0;
  const people = isRecipient ? message.to : [message.from].filter(Boolean);

  return {
    id: message.id,
    correspondentName: people.map(personName).join(', '),
    correspondentEmail: people
      .map(person => person.email)
      .filter(Boolean)
      .join(', '),
    avatarUrl: '',
    isRecipient,
    subject: message.subject,
    snippet: '',
    unread: message.unread,
    starred: false,
    labels: [],
    hasAttachments: message.has_attachments,
    messagesCount: 1,
    inboxName: '',
    date: formatListDate(message.date, { locale, now, yesterdayLabel }),
    dateTitle: formatFullDate(message.date, { locale }),
  };
};
