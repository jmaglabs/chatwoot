import { ATTENDANCE_PERMISSIONS, ROLES } from 'dashboard/constants/permissions';

export const GOOGLE_REVIEWS_ROUTE = 'google_business_reviews';

export const routes = [
  {
    path: 'google-business/reviews',
    name: GOOGLE_REVIEWS_ROUTE,
    meta: { permissions: [...ROLES, ATTENDANCE_PERMISSIONS] },
    component: () => import('./GoogleReviewsPage.vue'),
  },
];
