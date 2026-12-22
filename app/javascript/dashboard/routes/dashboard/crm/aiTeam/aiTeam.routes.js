import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { REPORTS_PERMISSIONS } from 'dashboard/constants/permissions';
import { ROUTES } from './helpers';

// The Central answers with the agents of this version: the Analista reads the
// reports and the Prospector creates leads, so the Central opens for
// administrators and for roles with Relatórios or Editar contatos (the API
// checks each agent again).
const central = {
  permissions: ['administrator', REPORTS_PERMISSIONS, 'contact_edit'],
  featureFlag: FEATURE_FLAGS.AI_AGENTS,
};

export const routes = [
  {
    path: 'ai-team',
    name: ROUTES.CENTRAL,
    meta: central,
    component: () => import('./pages/AiTeamCentralPage.vue'),
  },
  {
    // Switch the agents on and off and choose their autonomy.
    path: 'ai-team/settings',
    name: ROUTES.SETTINGS,
    meta: {
      permissions: ['administrator'],
      featureFlag: FEATURE_FLAGS.AI_AGENTS,
    },
    component: () => import('./pages/AiTeamSettingsPage.vue'),
  },
  {
    // Everything the team answered, did or proposed. Administrators see the
    // whole account, the others what they asked (the API filters it).
    path: 'ai-team/activity',
    name: ROUTES.ACTIVITY,
    meta: central,
    component: () => import('./pages/AiTeamActivityPage.vue'),
  },
];
