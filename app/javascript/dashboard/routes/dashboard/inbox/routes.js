import { frontendURL } from 'dashboard/helper/URLHelper';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import InboxListView from './InboxList.vue';
import {
  ROLES,
  CONVERSATION_PERMISSIONS,
} from 'dashboard/constants/permissions.js';

// The Caixa de Entrada is a list of notices only: each item leads to the
// conversation screen or to the Webmail, where the replies happen.
export const routes = [
  {
    path: frontendURL('accounts/:accountId/inbox-view'),
    name: 'inbox_view',
    component: InboxListView,
    meta: {
      featureFlag: FEATURE_FLAGS.INBOX_HUB,
      permissions: [...ROLES, ...CONVERSATION_PERMISSIONS],
    },
  },
  {
    // Old links to a conversation inside the Caixa de Entrada open the
    // conversation screen; email conversations go on to the Webmail there.
    path: frontendURL('accounts/:accountId/inbox-view/:type/:id'),
    name: 'inbox_view_conversation',
    redirect: to => ({
      name: 'inbox_conversation',
      params: {
        accountId: to.params.accountId,
        conversation_id: to.params.id,
      },
    }),
  },
];
