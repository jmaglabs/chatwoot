import { frontendURL } from '../../../../helper/URLHelper';

import SettingsWrapper from '../SettingsWrapper.vue';
import Index from './Index.vue';
import TemplateForm from './TemplateForm.vue';
import { TEMPLATE_PERMISSIONS } from 'dashboard/constants/permissions';

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/templates'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: 'settings_templates',
          component: Index,
          meta: {
            permissions: ['administrator', TEMPLATE_PERMISSIONS],
          },
        },
      ],
    },
    {
      // Not kept alive: each visit starts from a clean form.
      path: frontendURL('accounts/:accountId/settings/templates'),
      component: SettingsWrapper,
      props: { keepAlive: false },
      children: [
        {
          path: 'new',
          name: 'settings_templates_new',
          component: TemplateForm,
          meta: {
            permissions: ['administrator', TEMPLATE_PERMISSIONS],
          },
        },
        {
          path: ':inboxId/:templateId/edit',
          name: 'settings_templates_edit',
          component: TemplateForm,
          meta: {
            permissions: ['administrator', TEMPLATE_PERMISSIONS],
          },
        },
      ],
    },
  ],
};
