import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';

// Account-wide emergency pause and exit keywords for automated sends.
export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/automated-sends'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'crm_send_stop_settings',
          component: Index,
          meta: {
            permissions: ['administrator'],
          },
        },
      ],
    },
  ],
};
