import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import SupportCasesAPI from 'dashboard/api/supportCases';

export const SET_CRM_ALERTS_SUMMARY = 'SET_CRM_ALERTS_SUMMARY';

const counts = ({ open = 0, acknowledged = 0 } = {}) => ({
  open,
  acknowledged,
});

// Central de alertas: conversations the AI passed to people (handoffs) and
// cases the AI opened, each nobody attended yet (open) or someone is
// attending (acknowledged). Kept in Vuex because the sidebar badge and the
// alerts page share it. Each kind keeps its last count when its request fails
// (offline, or its module off for the account).
export const state = {
  summary: { handoffs: counts(), cases: counts() },
};

const total = ($state, key) =>
  $state.summary.handoffs[key] + $state.summary.cases[key];

export const getters = {
  getOpenCount: $state => total($state, 'open'),
  getSummary: $state => ({
    open: total($state, 'open'),
    acknowledged: total($state, 'acknowledged'),
  }),
};

export const actions = {
  async fetchSummary({ commit }) {
    const [handoffs, cases] = await Promise.allSettled([
      CrmAiAgentsAPI.getHandoffSummary(),
      SupportCasesAPI.summary(),
    ]);
    const update = {};
    if (handoffs.status === 'fulfilled') update.handoffs = handoffs.value.data;
    if (cases.status === 'fulfilled') update.cases = cases.value.data;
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
