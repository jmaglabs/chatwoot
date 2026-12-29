import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';

// Texts and buttons of "Solicitar pagamento" of the account. Administrators only.
export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/payment-requests'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'settings_payment_requests',
          component: Index,
          meta: {
            permissions: ['administrator'],
          },
        },
      ],
    },
  ],
};
