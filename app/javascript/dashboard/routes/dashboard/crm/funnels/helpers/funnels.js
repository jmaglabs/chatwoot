import { LocalStorage } from 'shared/helpers/localStorage';
import { LAST_FUNNEL_STORAGE_KEY } from './constants';

// Last board opened, per account.
const storedFunnels = () => {
  const stored = LocalStorage.get(LAST_FUNNEL_STORAGE_KEY);
  return stored && typeof stored === 'object' ? stored : {};
};

export const getLastFunnelId = accountId => {
  const value = Number(storedFunnels()[accountId]);
  return Number.isInteger(value) && value > 0 ? value : null;
};

export const setLastFunnelId = (accountId, funnelId) => {
  LocalStorage.updateJsonStore(
    LAST_FUNNEL_STORAGE_KEY,
    accountId,
    Number(funnelId)
  );
};

export const forgetLastFunnelId = (accountId, funnelId) => {
  if (getLastFunnelId(accountId) !== Number(funnelId)) return;
  LocalStorage.updateJsonStore(LAST_FUNNEL_STORAGE_KEY, accountId, null);
};

export const agentName = agent => agent?.available_name || agent?.name || '';

// Same rule as CrmFunnel#assignable_user?: administrators always; everyone
// when the funnel has no agents; otherwise only its agents.
export const assignableAgents = (agents, funnel) => {
  const memberIds = funnel?.member_ids || [];
  if (!memberIds.length) return agents;
  return agents.filter(
    agent => agent.role === 'administrator' || memberIds.includes(agent.id)
  );
};

export const sortByName = list =>
  [...list].sort((a, b) =>
    agentName(a).localeCompare(agentName(b), undefined, {
      sensitivity: 'base',
    })
  );
