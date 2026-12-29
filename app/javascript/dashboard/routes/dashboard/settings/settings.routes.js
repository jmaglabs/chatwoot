import { frontendURL } from '../../../helper/URLHelper';
import {
  ROLES,
  CONVERSATION_PERMISSIONS,
} from 'dashboard/constants/permissions.js';

import account from './account/account.routes';
import agent from './agents/agent.routes';
import assignmentPolicy from './assignmentPolicy/assignmentPolicy.routes';
import agentBot from './agentBots/agentBot.routes';
import attributes from './attributes/attributes.routes';
import automation from './automation/automation.routes';
import canned from './canned/canned.routes';
import callMenus from './callMenus/callMenus.routes';
import inbox from './inbox/inbox.routes';
import templates from './templates/templates.routes';
import whatsappFlows from './whatsappFlows/whatsappFlows.routes';
import integrations from './integrations/integrations.routes';
import labels from './labels/labels.routes';
import macros from './macros/macros.routes';
import reports from './reports/reports.routes';
import store from '../../../store';
import teams from './teams/teams.routes';
import profile from './profile/profile.routes';
import conversationWorkflow from './conversationWorkflow/conversationWorkflow.routes';
import copilot from './copilot/copilot.routes';
import crmAi from './crmAi/crmAi.routes';
import customRoles from './customRoles/customRoles.routes';
import data from './data/data.routes';
import crmSendStop from './crmSendStop/crmSendStop.routes';
import paymentRequests from './paymentRequests/paymentRequests.routes';
import privacy from './privacy/privacy.routes';
import googleAds from './googleAds/googleAds.routes';
import googleBusiness from './googleBusiness/googleBusiness.routes';
import metaCapi from './metaCapi/metaCapi.routes';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings'),
      name: 'settings_home',
      meta: {
        permissions: [...ROLES, ...CONVERSATION_PERMISSIONS],
      },
      redirect: to => {
        if (
          store.getters.getCurrentRole === 'administrator' &&
          store.getters.getCurrentCustomRoleId === null
        ) {
          return { name: 'general_settings_index', params: to.params };
        }

        return { name: 'canned_list', params: to.params };
      },
    },
    ...account.routes,
    ...agent.routes,
    ...customRoles.routes,
    ...assignmentPolicy.routes,
    ...agentBot.routes,
    ...attributes.routes,
    ...automation.routes,
    ...canned.routes,
    ...callMenus.routes,
    ...inbox.routes,
    ...templates.routes,
    ...whatsappFlows.routes,
    ...integrations.routes,
    ...data.routes,
    ...labels.routes,
    ...macros.routes,
    ...reports.routes,
    ...teams.routes,
    ...profile.routes,
    ...conversationWorkflow.routes,
    ...copilot.routes,
    ...crmAi.routes,
    ...crmSendStop.routes,
    ...paymentRequests.routes,
    ...privacy.routes,
    ...metaCapi.routes,
    ...googleAds.routes,
    ...googleBusiness.routes,
  ],
};
