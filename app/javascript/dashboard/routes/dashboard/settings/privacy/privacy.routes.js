import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';

// Privacidade (LGPD): requests of the data subject, anonymized contacts and
// the automatic retention of the account. Administrators only.
export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/privacy'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'settings_privacy',
          component: Index,
          meta: {
            permissions: ['administrator'],
          },
        },
      ],
    },
  ],
};
