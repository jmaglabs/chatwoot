import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import {
  AI_AGENT_PERMISSIONS,
  ATTENDANCE_PERMISSIONS,
  REPORTS_PERMISSIONS,
} from 'dashboard/constants/permissions';
import { ROUTES } from './helpers';

// The Central answers with the agents of this version: the Analista reads the
// reports, the Prospector and the Organizador work on contacts and the
// Supervisor reads the Fila, so the Central opens for administrators and for
// roles with Relatórios, Editar contatos or Ver atendimento (the API checks
// each agent again).
const central = {
  permissions: [
    'administrator',
    REPORTS_PERMISSIONS,
    'contact_edit',
    ATTENDANCE_PERMISSIONS,
  ],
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
    // Switch the agents on and off and choose their autonomy (administrators
    // and the roles with ai_agent_manage).
    path: 'ai-team/settings',
    name: ROUTES.SETTINGS,
    meta: {
      permissions: ['administrator', AI_AGENT_PERMISSIONS],
      featureFlag: FEATURE_FLAGS.AI_AGENTS,
    },
    component: () => import('./pages/AiTeamSettingsPage.vue'),
  },
  {
    // The Relacionamento: one per account. It spends AI in the name of the
    // company, so who manages agents configures it.
    path: 'ai-team/relationship',
    name: ROUTES.RELATIONSHIP,
    meta: {
      permissions: ['administrator', AI_AGENT_PERMISSIONS],
      featureFlag: FEATURE_FLAGS.AI_AGENTS,
    },
    component: () => import('../aiAgents/pages/AiCommentAgentPage.vue'),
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
