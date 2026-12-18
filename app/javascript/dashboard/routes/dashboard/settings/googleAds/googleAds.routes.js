import { frontendURL } from '../../../../helper/URLHelper';
import { FEATURE_FLAGS } from '../../../../featureFlags';
import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';

// Google Ads login of the account. Google comes back to this address after the
// permission (GoogleAds::CallbacksController).
export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/google-ads'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'google_ads_settings',
          component: Index,
          meta: {
            featureFlag: FEATURE_FLAGS.CRM_ADS,
            permissions: ['administrator'],
            // It clears ?result= and keeps showing how the login ended.
            reuseOnQueryChange: true,
          },
        },
      ],
    },
  ],
};
