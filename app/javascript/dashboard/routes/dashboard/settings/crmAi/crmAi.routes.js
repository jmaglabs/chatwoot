import { frontendURL } from '../../../../helper/URLHelper';

// The account AI budget and costs moved to the AI agents page (Costs and
// usage tab). The old Settings address still works and lands there.
export default {
  routes: [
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
