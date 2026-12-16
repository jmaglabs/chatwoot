import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';

// Account-wide AI settings: every CRM AI feature (agents, routers, reply
// suggestions) shares this switch and monthly budget. Administrators only.
export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/crm-ai'),
      meta: {
        permissions: ['administrator'],
      },
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'crm_ai_settings_index',
          component: Index,
          meta: {
            permissions: ['administrator'],
          },
        },
      ],
    },
  ],
};
