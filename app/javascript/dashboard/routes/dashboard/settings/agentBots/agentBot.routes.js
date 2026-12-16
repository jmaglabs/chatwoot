import { frontendURL } from '../../../../helper/URLHelper';

// External webhook bots are managed with the AI agents (Agents tab), so the
// account has a single place for automated answers. The old Settings address
// still works and lands there.
export default {
  routes: [
    {
      path: frontendURL('accounts/:accountId/settings/agent-bots'),
      name: 'agent_bots',
      meta: { permissions: ['administrator'] },
      redirect: to => ({
        name: 'crm_ai_agents_index',
        params: { accountId: to.params.accountId },
        query: { tab: 'agents' },
      }),
    },
  ],
};
