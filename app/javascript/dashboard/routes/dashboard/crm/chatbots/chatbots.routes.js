import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { AI_AGENT_PERMISSIONS } from 'dashboard/constants/permissions';
import { ROUTES } from './helpers/constants';

// Chatbots are set up by administrators and the roles with ai_agent_manage.
const meta = {
  permissions: ['administrator', AI_AGENT_PERMISSIONS],
  featureFlag: FEATURE_FLAGS.CHATBOTS,
};

export const routes = [
  {
    path: 'crm/chatbots',
    name: ROUTES.INDEX,
    meta,
    component: () => import('./pages/ChatbotsListPage.vue'),
  },
  {
    path: 'crm/chatbots/:chatbotId(\\d+)',
    name: ROUTES.EDITOR,
    meta,
    component: () => import('./pages/ChatbotEditorPage.vue'),
  },
];
