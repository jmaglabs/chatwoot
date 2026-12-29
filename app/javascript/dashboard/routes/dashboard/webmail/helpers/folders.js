// Folder and route helpers for the Webmail mailbox page. Folders are views
// over email conversations; labels reuse the "all" folder on the API. Remote
// folders are the ones of the email provider, read straight from there.
import { REPLY_MODES } from './recipients';

export const MAILBOX_FOLDERS = [
  'inbox',
  'starred',
  'sent',
  'archived',
  'drafts',
  'spam',
  'trash',
];

export const DEFAULT_FOLDER = 'inbox';

export const FOLDER_ROUTE_PATTERN = MAILBOX_FOLDERS.join('|');

export const FOLDER_ICONS = {
  inbox: 'i-lucide-inbox',
  starred: 'i-lucide-star',
  sent: 'i-lucide-send',
  archived: 'i-lucide-archive',
  drafts: 'i-lucide-file-pen-line',
  spam: 'i-lucide-shield-alert',
  trash: 'i-lucide-trash-2',
};

export const folderLinkClass = isActive => [
  'flex h-8 min-w-0 items-center gap-2.5 rounded-lg px-2 text-sm transition-colors focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand',
  isActive
    ? 'bg-n-alpha-2 font-medium text-n-slate-12'
    : 'text-n-slate-11 hover:bg-n-alpha-1 hover:text-n-slate-12',
];

export const WEBMAIL_ROUTES = {
  DASHBOARD: 'webmail_dashboard',
  FOLDER: 'webmail_folder',
  THREAD: 'webmail_thread',
  LABEL: 'webmail_label',
  LABEL_THREAD: 'webmail_label_thread',
  COMPOSE: 'webmail_compose',
  REMOTE_FOLDER: 'webmail_remote_folder',
  REMOTE_MESSAGE: 'webmail_remote_message',
};

// Every route that belongs to Webmail, including the classic conversation
// view used by "Abrir como conversa" and by notifications.
export const WEBMAIL_ROUTE_NAMES = [
  ...Object.values(WEBMAIL_ROUTES),
  'webmail_conversation',
];

// Email conversations open in the Webmail, never in the conversation screens.
export const webmailThreadRoute = ({ accountId, conversationId, inboxId }) => ({
  name: WEBMAIL_ROUTES.THREAD,
  params: {
    accountId,
    folder: DEFAULT_FOLDER,
    conversationId: String(conversationId),
  },
  query: inboxId ? { inbox_id: String(inboxId) } : {},
});

// Opens the conversation already answering or forwarding one of its messages.
export const replyRoute = ({ mode, messageId, ...thread }) => {
  const route = webmailThreadRoute(thread);
  return {
    ...route,
    query: { ...route.query, reply: mode, message: String(messageId) },
  };
};

export const webmailInboxRoute = ({ accountId, inboxId }) => ({
  name: WEBMAIL_ROUTES.FOLDER,
  params: { accountId, folder: DEFAULT_FOLDER },
  query: { inbox_id: String(inboxId) },
});

export const ACTION_ICONS = {
  archive: 'i-lucide-archive',
  unarchive: 'i-lucide-archive-restore',
  trash: 'i-lucide-trash-2',
  restore: 'i-lucide-undo-2',
  spam: 'i-lucide-shield-alert',
  not_spam: 'i-lucide-shield-check',
  read: 'i-lucide-mail-open',
  unread: 'i-lucide-mail',
  star: 'i-lucide-star',
  unstar: 'i-lucide-star-off',
  add_labels: 'i-lucide-tag',
  remove_labels: 'i-lucide-tags',
  delete_forever: 'i-lucide-trash',
};

// Actions that ask for a label before running.
export const LABEL_ACTIONS = ['add_labels', 'remove_labels'];

// Only change what the person sees; the others change the thread for everyone.
export const PERSONAL_ACTIONS = ['read', 'unread', 'star', 'unstar'];

export const actionLabelKey = action =>
  `WEBMAIL.ACTIONS.${String(action).toUpperCase()}`;

// Actions shown as icon buttons (primary) and inside the "more" menu for the
// selected threads of a folder. Names match the bulk endpoint actions.
const COMMON_MORE_ACTIONS = [
  'read',
  'unread',
  'star',
  'unstar',
  'add_labels',
  'remove_labels',
];

const FOLDER_ACTIONS = {
  inbox: {
    primary: ['archive', 'trash'],
    more: [...COMMON_MORE_ACTIONS, 'spam'],
  },
  starred: {
    primary: ['archive', 'trash'],
    more: [...COMMON_MORE_ACTIONS, 'spam'],
  },
  sent: {
    primary: ['archive', 'trash'],
    more: [...COMMON_MORE_ACTIONS, 'spam'],
  },
  archived: {
    primary: ['unarchive', 'trash'],
    more: [...COMMON_MORE_ACTIONS, 'spam'],
  },
  spam: { primary: ['not_spam', 'trash'], more: COMMON_MORE_ACTIONS },
  trash: {
    primary: ['restore'],
    more: ['read', 'unread', 'add_labels', 'remove_labels'],
  },
  label: {
    primary: ['archive', 'trash'],
    more: [...COMMON_MORE_ACTIONS, 'spam'],
  },
};

const toPositiveInt = value => {
  const number = Number.parseInt(value, 10);
  return Number.isInteger(number) && number > 0 ? number : null;
};

const firstValue = value => (Array.isArray(value) ? value[0] : value);

export const isMailboxFolder = folder => MAILBOX_FOLDERS.includes(folder);

export const getMailboxContext = (route = {}) => {
  const params = route.params || {};
  const query = route.query || {};
  const label = params.label ? String(params.label) : null;
  const remoteFolderId = params.remoteFolderId || null;
  let folder = null;
  if (!label && !remoteFolderId) {
    folder = isMailboxFolder(params.folder) ? params.folder : DEFAULT_FOLDER;
  }
  const searchQuery = firstValue(query.q);
  const replyMode = firstValue(query.reply);

  return {
    folder,
    label,
    remoteFolderId,
    remoteMessageId: params.remoteMessageId || null,
    threadId: toPositiveInt(params.conversationId),
    inboxId: toPositiveInt(firstValue(query.inbox_id)),
    page: toPositiveInt(firstValue(query.page)) || 1,
    query: typeof searchQuery === 'string' ? searchQuery.trim() : '',
    draftId: toPositiveInt(firstValue(query.draft)),
    replyMode: Object.values(REPLY_MODES).includes(replyMode)
      ? replyMode
      : null,
    replyMessageId: toPositiveInt(firstValue(query.message)),
  };
};

export const apiFolderFor = ({ folder, label } = {}) =>
  label ? 'all' : folder || DEFAULT_FOLDER;

export const buildListQuery = ({ inboxId, page, query } = {}) => {
  const result = {};
  if (inboxId) result.inbox_id = String(inboxId);
  if (page && page > 1) result.page = String(page);
  if (query) result.q = query;
  return result;
};

export const listRoute = ({
  accountId,
  folder,
  label,
  remoteFolderId,
  inboxId,
  page,
  query,
} = {}) => {
  const routeQuery = buildListQuery({ inboxId, page, query });
  if (remoteFolderId) {
    return {
      name: WEBMAIL_ROUTES.REMOTE_FOLDER,
      params: { accountId, remoteFolderId },
      query: routeQuery,
    };
  }
  if (label) {
    return {
      name: WEBMAIL_ROUTES.LABEL,
      params: { accountId, label },
      query: routeQuery,
    };
  }
  if (!folder || folder === DEFAULT_FOLDER) {
    return {
      name: WEBMAIL_ROUTES.DASHBOARD,
      params: { accountId },
      query: routeQuery,
    };
  }
  return {
    name: WEBMAIL_ROUTES.FOLDER,
    params: { accountId, folder },
    query: routeQuery,
  };
};

export const threadRoute = ({
  accountId,
  folder,
  label,
  threadId,
  inboxId,
  page,
  query,
  draftId,
} = {}) => {
  const routeQuery = buildListQuery({ inboxId, page, query });
  if (draftId) routeQuery.draft = String(draftId);
  if (label) {
    return {
      name: WEBMAIL_ROUTES.LABEL_THREAD,
      params: { accountId, label, conversationId: threadId },
      query: routeQuery,
    };
  }
  return {
    name: WEBMAIL_ROUTES.THREAD,
    params: {
      accountId,
      folder: folder || DEFAULT_FOLDER,
      conversationId: threadId,
    },
    query: routeQuery,
  };
};

export const remoteMessageRoute = ({
  accountId,
  remoteFolderId,
  remoteMessageId,
  inboxId,
  page,
  query,
} = {}) => ({
  name: WEBMAIL_ROUTES.REMOTE_MESSAGE,
  params: { accountId, remoteFolderId, remoteMessageId },
  query: buildListQuery({ inboxId, page, query }),
});

export const composeRoute = ({ accountId, inboxId, draftId } = {}) => {
  const query = buildListQuery({ inboxId });
  if (draftId) query.draft = String(draftId);
  return { name: WEBMAIL_ROUTES.COMPOSE, params: { accountId }, query };
};

// Previous/next thread of the loaded page, for the read view arrows.
export const neighborThreadIds = (threads = [], threadId = null) => {
  const index = threads.findIndex(thread => thread.id === Number(threadId));
  if (index === -1) return { previousId: null, nextId: null };
  return {
    previousId: threads[index - 1]?.id ?? null,
    nextId: threads[index + 1]?.id ?? null,
  };
};

export const folderActions = ({ folder, label } = {}) => {
  const key = label ? 'label' : folder;
  return FOLDER_ACTIONS[key] || FOLDER_ACTIONS[DEFAULT_FOLDER];
};

// Actions for the read view toolbar, based on where the thread lives now
// (the URL folder can be stale after an action).
export const threadActions = (thread = {}) => {
  if (thread.mailbox_folder === 'trash') {
    return thread.can_delete ? ['restore', 'delete_forever'] : ['restore'];
  }
  if (thread.mailbox_folder === 'spam') return ['not_spam', 'trash'];
  if (thread.status === 'resolved') return ['unarchive', 'trash', 'spam'];
  return ['archive', 'trash', 'spam'];
};
