import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import SupportCasesAPI from 'dashboard/api/supportCases';

export const SET_CRM_ALERTS_SUMMARY = 'SET_CRM_ALERTS_SUMMARY';

const counts = ({ open = 0, acknowledged = 0 } = {}) => ({
  open,
  acknowledged,
});

// Central de alertas: conversations the AI passed to people (handoffs) and
// cases the AI opened, each nobody attended yet (open) or someone is
// attending (acknowledged), and the AI spending alerts of the month nobody saw
// yet (budget, only for administrators). Kept in Vuex because the sidebar badge and the
// alerts page share it. Each kind keeps its last count when its request fails
// (offline, or its module off for the account).
export const state = {
  summary: { handoffs: counts(), cases: counts(), budget: counts() },
};

const total = ($state, key) =>
  Object.values($state.summary).reduce((sum, kind) => sum + kind[key], 0);

export const getters = {
  getOpenCount: $state => total($state, 'open'),
  getSummary: $state => ({
    open: total($state, 'open'),
    acknowledged: total($state, 'acknowledged'),
  }),
};

export const actions = {
  async fetchSummary({ commit, rootGetters }) {
    const isAdmin = rootGetters?.getCurrentRole === 'administrator';
    const [handoffs, cases, budget] = await Promise.allSettled([
      CrmAiAgentsAPI.getHandoffSummary(),
      SupportCasesAPI.summary(),
      isAdmin ? CrmAiAgentsAPI.getBudgetAlertSummary() : { data: {} },
    ]);
    const update = {};
    if (handoffs.status === 'fulfilled') update.handoffs = handoffs.value.data;
    if (cases.status === 'fulfilled') update.cases = cases.value.data;
    if (budget.status === 'fulfilled') update.budget = budget.value.data;
    if (Object.keys(update).length) commit(SET_CRM_ALERTS_SUMMARY, update);
  },
};

export const mutations = {
  [SET_CRM_ALERTS_SUMMARY]($state, update = {}) {
    $state.summary = {
      handoffs: update.handoffs
        ? counts(update.handoffs)
        : $state.summary.handoffs,
      cases: update.cases ? counts(update.cases) : $state.summary.cases,
      budget: update.budget ? counts(update.budget) : $state.summary.budget,
    };
  },
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
