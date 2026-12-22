import { frontendURL } from '../../../../helper/URLHelper';

import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';
import MenuForm from './MenuForm.vue';

// Configurações > Canais > Menus de atendimento (URA of the "Ligação (Twilio)" inboxes). The list only lists;
// creating and editing happen on their own screen.
export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/call-menus'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'settings_call_menus',
          component: Index,
          meta: { permissions: ['administrator'] },
        },
      ],
    },
    {
      // Not kept alive: each visit starts from a clean form.
      path: frontendURL('accounts/:accountId/settings/call-menus'),
      component: SettingsWrapper,
      props: { keepAlive: false },
      children: [
        {
          path: 'new',
          name: 'settings_call_menus_new',
          component: MenuForm,
          meta: { permissions: ['administrator'] },
        },
        {
          path: ':menuId/edit',
          name: 'settings_call_menus_edit',
          component: MenuForm,
          meta: { permissions: ['administrator'] },
        },
      ],
    },
  ],
};
