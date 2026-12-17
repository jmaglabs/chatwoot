import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';

// Meta Conversions API of the account: one page with token, inboxes, test
// event and privacy terms.
export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/meta'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'meta_capi_settings',
          component: Index,
          meta: {
            permissions: ['administrator'],
          },
        },
      ],
    },
  ],
};
