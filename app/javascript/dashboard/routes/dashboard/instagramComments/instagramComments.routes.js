import { INSTAGRAM_COMMENTS_ACCESS } from 'dashboard/composables/useInstagramCommentsAccess';

export const INSTAGRAM_COMMENTS_ROUTE = 'instagram_comments';

export const routes = [
  {
    path: 'instagram/comments',
    name: INSTAGRAM_COMMENTS_ROUTE,
    meta: INSTAGRAM_COMMENTS_ACCESS,
    component: () => import('./InstagramCommentsPage.vue'),
  },
];
