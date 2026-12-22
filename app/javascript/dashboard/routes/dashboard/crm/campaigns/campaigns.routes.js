import { ROUTES } from './helpers/constants';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { CAMPAIGN_PERMISSIONS } from 'dashboard/constants/permissions';

// Funnel campaigns send to many customers at once: administrators and the
// roles with campaign_manage (only on the funnels they see).
const administrators = {
  featureFlag: FEATURE_FLAGS.CRM_CAMPAIGNS,
  permissions: ['administrator', CAMPAIGN_PERMISSIONS],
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
