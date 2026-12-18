import { ROUTES } from './helpers/constants';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

// Funnel campaigns send to many customers at once: administrators only.
const administrators = {
  featureFlag: FEATURE_FLAGS.CRM_CAMPAIGNS,
  permissions: ['administrator'],
};

export const routes = [
  {
    path: 'crm/campaigns',
    name: ROUTES.INDEX,
    meta: administrators,
    component: () => import('./pages/CampaignsListPage.vue'),
  },
  {
    path: 'crm/campaigns/new',
    name: ROUTES.NEW,
    meta: administrators,
    component: () => import('./pages/CampaignFormPage.vue'),
  },
  {
    path: 'crm/campaigns/:campaignId(\\d+)',
    name: ROUTES.DETAIL,
    meta: administrators,
    component: () => import('./pages/CampaignDetailPage.vue'),
  },
  {
    path: 'crm/campaigns/:campaignId(\\d+)/edit',
    name: ROUTES.EDIT,
    meta: administrators,
    component: () => import('./pages/CampaignFormPage.vue'),
  },
];
