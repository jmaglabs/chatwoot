import { frontendURL } from '../../../helper/URLHelper';
import { FEATURE_FLAGS } from '../../../featureFlags';
import { FOLDER_ROUTE_PATTERN, WEBMAIL_ROUTES } from './helpers/folders';

const MailboxPage = () => import('./MailboxPage.vue');

const meta = {
  featureFlag: FEATURE_FLAGS.WEBMAIL,
  permissions: [
    'administrator',
    'agent',
    'conversation_manage',
    'conversation_unassigned_manage',
    'conversation_participating_manage',
  ],
};

const folderPath = `webmail/:folder(${FOLDER_ROUTE_PATTERN})`;

// Every mailbox URL renders the same page, so moving between folders, threads
// and the compose form keeps the loaded list and accounts. The email account
// (?inbox_id), page (?page) and search (?q) live in the query string. The
// classic conversation view (webmail_conversation) stays in
// conversation.routes.js for "Abrir como conversa" and notifications.
export const routes = [
  {
    path: frontendURL('accounts/:accountId/webmail'),
    name: WEBMAIL_ROUTES.DASHBOARD,
    meta,
    component: MailboxPage,
  },
  {
    path: frontendURL('accounts/:accountId/webmail/compose'),
    name: WEBMAIL_ROUTES.COMPOSE,
    meta,
    component: MailboxPage,
  },
  {
    path: frontendURL(`accounts/:accountId/${folderPath}`),
    name: WEBMAIL_ROUTES.FOLDER,
    meta,
    component: MailboxPage,
  },
  {
    path: frontendURL(
      `accounts/:accountId/${folderPath}/threads/:conversationId(\\d+)`
    ),
    name: WEBMAIL_ROUTES.THREAD,
    meta,
    component: MailboxPage,
  },
  {
    path: frontendURL('accounts/:accountId/webmail/label/:label'),
    name: WEBMAIL_ROUTES.LABEL,
    meta,
    component: MailboxPage,
  },
  {
    path: frontendURL(
      'accounts/:accountId/webmail/label/:label/threads/:conversationId(\\d+)'
    ),
    name: WEBMAIL_ROUTES.LABEL_THREAD,
    meta,
    component: MailboxPage,
  },
];
