import { INSTAGRAM_COMMENTS_ACCESS } from 'dashboard/composables/useInstagramCommentsAccess';

export const INSTAGRAM_COMMENTS_ROUTE = 'instagram_comments';
export const AUTOMATION_ROUTES = {
  LIST: 'instagram_comment_automations',
  NEW: 'instagram_comment_automations_new',
  EDIT: 'instagram_comment_automations_edit',
  HISTORY: 'instagram_comment_automations_history',
};

const ONLY_ADMINISTRATORS = {
  ...INSTAGRAM_COMMENTS_ACCESS,
  permissions: ['administrator'],
};

export const routes = [
  {
    path: 'instagram/comments',
    name: INSTAGRAM_COMMENTS_ROUTE,
    meta: INSTAGRAM_COMMENTS_ACCESS,
    component: () => import('./InstagramCommentsPage.vue'),
  },
  {
    path: 'instagram/automations',
    name: AUTOMATION_ROUTES.LIST,
    meta: ONLY_ADMINISTRATORS,
    component: () => import('./automations/AutomationsPage.vue'),
  },
  {
    path: 'instagram/automations/new',
    name: AUTOMATION_ROUTES.NEW,
    meta: ONLY_ADMINISTRATORS,
    component: () => import('./automations/AutomationEditorPage.vue'),
  },
  {
    path: 'instagram/automations/:automationId',
    name: AUTOMATION_ROUTES.EDIT,
    meta: ONLY_ADMINISTRATORS,
    component: () => import('./automations/AutomationEditorPage.vue'),
  },
  {
    path: 'instagram/automations/:automationId/history',
    name: AUTOMATION_ROUTES.HISTORY,
    meta: ONLY_ADMINISTRATORS,
    component: () => import('./automations/AutomationHistoryPage.vue'),
  },
];
