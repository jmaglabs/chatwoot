import { ATTENDANCE_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';

export const GOOGLE_REVIEWS_ROUTE = 'google_business_reviews';
export const GOOGLE_POSTS_ROUTES = {
  LIST: 'google_business_posts',
  NEW: 'google_business_posts_new',
  EDIT: 'google_business_posts_edit',
};

const ADMIN = { permissions: ['administrator'] };
const composePage = () => import('../social/ComposePage.vue');

export const routes = [
  {
    path: 'google-business/reviews',
    name: GOOGLE_REVIEWS_ROUTE,
    meta: { permissions: [...ROLES, ATTENDANCE_PERMISSIONS] },
    component: () => import('./GoogleReviewsPage.vue'),
  },
  {
    path: 'google-business/posts',
    name: GOOGLE_POSTS_ROUTES.LIST,
    meta: ADMIN,
    component: () => import('./GooglePostsPage.vue'),
  },
  {
    path: 'google-business/posts/new',
    name: GOOGLE_POSTS_ROUTES.NEW,
    meta: ADMIN,
    props: { onlyGoogle: true },
    component: composePage,
  },
  {
    path: 'google-business/posts/:publicationId/edit',
    name: GOOGLE_POSTS_ROUTES.EDIT,
    meta: ADMIN,
    props: { onlyGoogle: true },
    component: composePage,
  },
];
