import { SOCIAL_ACCESS } from 'dashboard/composables/useSocialAccess';

export const SOCIAL_ROUTES = {
  POSTS: 'social_posts',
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
    path: 'social/library',
    name: SOCIAL_ROUTES.LIBRARY,
    meta: SOCIAL_ACCESS,
    component: () => import('./LibraryPage.vue'),
  },
];
