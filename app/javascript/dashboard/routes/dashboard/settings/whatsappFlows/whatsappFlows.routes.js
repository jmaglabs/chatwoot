import { frontendURL } from '../../../../helper/URLHelper';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';

import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/whatsapp-flows'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'settings_whatsapp_flows',
          component: Index,
          meta: {
            permissions: ['administrator'],
            featureFlag: FEATURE_FLAGS.WHATSAPP_FLOWS,
          },
        },
      ],
    },
  ],
};
