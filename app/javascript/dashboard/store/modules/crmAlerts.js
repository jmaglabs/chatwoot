import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';

export const SET_CRM_ALERTS_SUMMARY = 'SET_CRM_ALERTS_SUMMARY';

// Central de alertas: how many conversations the AI passed to people and
// nobody attended yet (open) or someone is attending (acknowledged). Kept in
// Vuex because the sidebar badge and the alerts page share it.
export const state = {
  summary: { open: 0, acknowledged: 0 },
};

export const getters = {
  getOpenCount: $state => $state.summary.open,
  getSummary: $state => $state.summary,
};

export const actions = {
  async fetchSummary({ commit }) {
    try {
      const { data } = await CrmAiAgentsAPI.getHandoffSummary();
      commit(SET_CRM_ALERTS_SUMMARY, data);
    } catch (error) {
      // The last known count stays; the next live update tries again.
    }
  },
};

export const mutations = {
  [SET_CRM_ALERTS_SUMMARY]($state, { open = 0, acknowledged = 0 } = {}) {
    $state.summary = { open, acknowledged };
  },
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
