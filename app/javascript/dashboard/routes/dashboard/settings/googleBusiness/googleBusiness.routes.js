import { frontendURL } from '../../../../helper/URLHelper';
import { FEATURE_FLAGS } from '../../../../featureFlags';
import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';

// Google Business Profile of the account, opened from Conexões. Google comes
// back to this address after the permission (GoogleBusiness::CallbacksController).
export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/google-business'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'google_business_settings',
          component: Index,
          meta: {
            featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
            permissions: ['administrator'],
            // It clears ?result= and keeps showing how the login ended.
            reuseOnQueryChange: true,
          },
        },
      ],
    },
  ],
};
