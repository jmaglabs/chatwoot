import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import AiSettingsPage from './AiSettingsPage.vue';
import { AI_SETTINGS_ROUTE } from '../../crm/aiAgents/helpers';

// Settings > Inteligência artificial: the account's own AI provider key, model
// and address, plus the optional OpenRouter key. Every AI feature reads only
// this; there is no instance-wide key.
//
// The account AI budget and costs live on the AI agents page (Costs and usage
// tab). The old Settings address still works and lands there.

export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/ai'),
      component: SettingsWrapper,
      children: [
        {
          path: '',
          name: AI_SETTINGS_ROUTE,
          component: AiSettingsPage,
          meta: { permissions: ['administrator'] },
        },
      ],
    },
    {
      path: frontendURL('accounts/:accountId/settings/crm-ai'),
      name: 'crm_ai_settings_index',
      meta: { permissions: ['administrator'] },
      redirect: to => ({
        name: 'crm_ai_agents_index',
        params: { accountId: to.params.accountId },
        query: { tab: 'costs' },
      }),
    },
  ],
};
