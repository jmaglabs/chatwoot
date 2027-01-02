import { ATTENDANCE_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';
import { SYSTEMS } from 'dashboard/helper/systems';

export const GOOGLE_REVIEWS_ROUTE = 'google_business_reviews';
export const GOOGLE_POSTS_ROUTES = {
  LIST: 'google_business_posts',
  NEW: 'google_business_posts_new',
  EDIT: 'google_business_posts_edit',
};
export const GOOGLE_NUMBERS_ROUTE = 'google_business_numbers';
export const GOOGLE_DETAILS_ROUTE = 'google_business_details';
export const GOOGLE_PHOTOS_ROUTE = 'google_business_photos';

// Google Business is part of the Social media system.
const SOCIAL = { system: SYSTEMS.SOCIAL };
const ADMIN = { ...SOCIAL, permissions: ['administrator'] };
const composePage = () => import('../social/ComposePage.vue');

export const routes = [
  {
    path: 'google-business/reviews',
    name: GOOGLE_REVIEWS_ROUTE,
    meta: { ...SOCIAL, permissions: [...ROLES, ATTENDANCE_PERMISSIONS] },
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
  {
    path: 'google-business/numbers',
    name: GOOGLE_NUMBERS_ROUTE,
    meta: ADMIN,
    component: () => import('./GoogleNumbersPage.vue'),
  },
  {
    path: 'google-business/profile',
    name: GOOGLE_DETAILS_ROUTE,
    meta: ADMIN,
    component: () => import('./GoogleDetailsPage.vue'),
  },
  {
    path: 'google-business/photos',
    name: GOOGLE_PHOTOS_ROUTE,
    meta: ADMIN,
    component: () => import('./GooglePhotosPage.vue'),
  },
];
