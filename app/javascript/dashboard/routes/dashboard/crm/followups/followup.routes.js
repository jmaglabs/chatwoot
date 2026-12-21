import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { ROUTES } from './helpers/constants';

// Follow-up flows are configured by administrators only.
const administrators = {
  permissions: ['administrator'],
  featureFlag: FEATURE_FLAGS.CRM_FOLLOWUPS,
};

// The queue shows agents only the conversations of their inboxes.
const everyone = {
  permissions: ['administrator', 'agent', 'custom_role'],
  featureFlag: FEATURE_FLAGS.CRM_FOLLOWUPS,
};

export const routes = [
  {
    path: 'crm/followups',
    name: ROUTES.INDEX,
    meta: administrators,
    component: () => import('./pages/FollowupsListPage.vue'),
  },
  {
    path: 'crm/followups/queue',
    name: ROUTES.QUEUE,
    meta: everyone,
    component: () => import('./pages/FollowupQueuePage.vue'),
  },
  {
    path: 'crm/followups/new',
    name: ROUTES.NEW,
    meta: administrators,
    component: () => import('./pages/FollowupBuilderPage.vue'),
  },
  {
    path: 'crm/followups/:flowId(\\d+)',
    name: ROUTES.BUILDER,
    meta: administrators,
    component: () => import('./pages/FollowupBuilderPage.vue'),
  },
];
