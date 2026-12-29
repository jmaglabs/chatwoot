import { frontendURL } from '../../../../helper/URLHelper';
import { FEATURE_FLAGS } from '../../../../featureFlags';
import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';
import Profile from './Profile.vue';

const meta = {
  featureFlag: FEATURE_FLAGS.INBOX_MANAGEMENT,
  permissions: ['administrator'],
  // What changes in the address (?login=, ?tab=, ?result=) keeps the page.
  reuseOnQueryChange: true,
};

// Google Business in Conexões: each profile is one connection, with its page.
// Google comes back to these addresses after the permission
// (GoogleBusiness::CallbacksController).
export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/google-business'),
      component: SettingsWrapper,
      children: [
        // Nova conexão: enters with Google and adds profiles.
        { path: '', name: 'google_business_settings', component: Index, meta },
        {
          path: ':profileId(\\d+)',
          name: 'google_business_profile',
          component: Profile,
          meta: { ...meta, stableScrollbar: true },
        },
      ],
    },
  ],
};
