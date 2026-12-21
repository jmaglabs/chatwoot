import {
  CRM_EDIT_PERMISSIONS,
  CRM_PERMISSIONS,
  ROLES,
} from 'dashboard/constants/permissions';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { ROUTES } from './helpers/constants';

const viewers = {
  permissions: [...ROLES, CRM_PERMISSIONS],
  featureFlag: FEATURE_FLAGS.CRM_FUNNELS,
};
const editors = {
  permissions: [...ROLES, CRM_EDIT_PERMISSIONS],
  featureFlag: FEATURE_FLAGS.CRM_FUNNELS,
};
const administrators = {
  permissions: ['administrator'],
  featureFlag: FEATURE_FLAGS.CRM_FUNNELS,
};
// Lead sources and lead rules belong to the Leads module.
const leadAdministrators = {
  permissions: ['administrator'],
  featureFlag: FEATURE_FLAGS.CRM_LEADS,
};

const FUNNEL = 'crm/funnels/:funnelId(\\d+)';

export const routes = [
  // The old sales board now opens the funnels.
  {
    path: 'crm/kanban',
    name: 'crm_kanban',
    redirect: { name: ROUTES.INDEX },
  },
  {
    path: 'crm/funnels',
    name: ROUTES.INDEX,
    meta: viewers,
    component: () => import('./pages/FunnelsIndexPage.vue'),
  },
  {
    path: 'crm/funnels/manage',
    name: ROUTES.MANAGE,
    meta: administrators,
    component: () => import('./pages/FunnelsManagePage.vue'),
  },
  {
    path: 'crm/funnels/new',
    name: ROUTES.NEW,
    meta: administrators,
    component: () => import('./pages/FunnelNewPage.vue'),
  },
  {
    path: 'crm/funnels/lead-sources',
    name: ROUTES.LEAD_SOURCES,
    meta: leadAdministrators,
    component: () => import('./pages/LeadSourcesPage.vue'),
  },
  {
    path: 'crm/funnels/lead-sources/new',
    name: ROUTES.LEAD_SOURCE_NEW,
    meta: leadAdministrators,
    component: () => import('./pages/LeadSourcePage.vue'),
  },
  {
    path: 'crm/funnels/lead-sources/:sourceId(\\d+)',
    name: ROUTES.LEAD_SOURCE,
    meta: leadAdministrators,
    component: () => import('./pages/LeadSourcePage.vue'),
  },
  {
    path: 'crm/funnels/lead-rules',
    name: ROUTES.LEAD_RULES,
    meta: leadAdministrators,
    component: () => import('./pages/LeadRulesPage.vue'),
  },
  {
    path: 'crm/funnels/lead-rules/new',
    name: ROUTES.LEAD_RULE_NEW,
    meta: leadAdministrators,
    component: () => import('./pages/LeadRulePage.vue'),
  },
  {
    path: 'crm/funnels/lead-rules/:ruleId(\\d+)',
    name: ROUTES.LEAD_RULE,
    meta: leadAdministrators,
    component: () => import('./pages/LeadRulePage.vue'),
  },
  {
    path: FUNNEL,
    name: ROUTES.BOARD,
    meta: viewers,
    component: () => import('./pages/FunnelBoardPage.vue'),
  },
  {
    path: `${FUNNEL}/settings`,
    name: ROUTES.SETTINGS,
    meta: administrators,
    component: () => import('./pages/FunnelSettingsPage.vue'),
  },
  {
    path: `${FUNNEL}/settings/stages/new`,
    name: ROUTES.STAGE_NEW,
    meta: administrators,
    component: () => import('./pages/StagePage.vue'),
  },
  {
    path: `${FUNNEL}/settings/stages/:stageId(\\d+)`,
    name: ROUTES.STAGE,
    meta: administrators,
    component: () => import('./pages/StagePage.vue'),
  },
  {
    path: `${FUNNEL}/tasks/new`,
    name: ROUTES.TASK_NEW,
    meta: editors,
    component: () => import('./pages/TaskPage.vue'),
  },
  {
    path: `${FUNNEL}/tasks/:taskId(\\d+)`,
    name: ROUTES.TASK,
    meta: viewers,
    component: () => import('./pages/TaskPage.vue'),
  },
];
