import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { ROUTES } from './helpers/constants';

// Chatbots are set up by administrators only.
const meta = {
  permissions: ['administrator'],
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
