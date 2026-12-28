import { SOCIAL_ACCESS } from 'dashboard/composables/useSocialAccess';

export const SOCIAL_ROUTES = {
  POSTS: 'social_posts',
  NEW_POST: 'social_posts_new',
  EDIT_POST: 'social_posts_edit',
  LIBRARY: 'social_library',
};

export const routes = [
  {
    path: 'social/posts',
    name: SOCIAL_ROUTES.POSTS,
    meta: SOCIAL_ACCESS,
    component: () => import('./PostsPage.vue'),
  },
  {
    path: 'social/posts/new',
    name: SOCIAL_ROUTES.NEW_POST,
    meta: SOCIAL_ACCESS,
    component: () => import('./ComposePage.vue'),
  },
  {
    path: 'social/posts/:publicationId/edit',
    name: SOCIAL_ROUTES.EDIT_POST,
    meta: SOCIAL_ACCESS,
    component: () => import('./ComposePage.vue'),
  },
  {
    path: 'social/library',
    name: SOCIAL_ROUTES.LIBRARY,
    meta: SOCIAL_ACCESS,
    component: () => import('./LibraryPage.vue'),
  },
];
