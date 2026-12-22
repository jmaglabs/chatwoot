import { frontendURL } from '../../../../helper/URLHelper';
import SettingsWrapper from '../SettingsWrapper.vue';
import AiSettingsPage from './AiSettingsPage.vue';
import { AI_SETTINGS_ROUTE, ROUTES } from '../../crm/aiAgents/helpers';

// Settings > Configurações da IA, in tabs (?tab=): the account's own AI provider
// keys, the defaults of the agents, the AI of the Equipe de IA, the web search
// and the voices. Every AI feature reads only this; there is no instance-wide
// key.
//
// The account AI budget and costs live in Agente de IA > Custos e uso. The old
// Settings address still works and lands there.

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
          // The tabs live in ?tab=: changing tab keeps the page (no reload)
          // and the scrollbar keeps its place, so the header does not move.
          meta: {
            permissions: ['administrator'],
            reuseOnQueryChange: true,
            stableScrollbar: true,
          },
        },
      ],
    },
    {
      path: frontendURL('accounts/:accountId/settings/crm-ai'),
      name: 'crm_ai_settings_index',
      meta: { permissions: ['administrator'] },
      redirect: to => ({
        name: ROUTES.USAGE,
        params: { accountId: to.params.accountId },
      }),
    },
  ],
};
