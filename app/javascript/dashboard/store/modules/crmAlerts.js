import CrmNeedsYouAPI from 'dashboard/api/crmNeedsYou';

export const SET_CRM_ALERTS_SUMMARY = 'SET_CRM_ALERTS_SUMMARY';

const empty = () => ({
  total: 0,
  guidance: 0,
  decide: 0,
});

// "Precisa de você": how much waits for the person. `total` is the menu badge
// (a conversation counted once), `decide` the tab "Para decidir" and `guidance`
// the tab "Aguardando orientação". Kept in Vuex because the menu and the page
// share it. The last numbers stay when the request fails (offline).
export const state = {
  summary: empty(),
};

export const getters = {
  getOpenCount: $state => $state.summary.total,
  getSummary: $state => $state.summary,
};

export const actions = {
  async fetchSummary({ commit }) {
    try {
      const { data } = await CrmNeedsYouAPI.get();
      commit(SET_CRM_ALERTS_SUMMARY, data);
    } catch {
      // Keeps the last numbers.
    }
  },
};

export const mutations = {
  [SET_CRM_ALERTS_SUMMARY]($state, summary) {
    $state.summary = { ...empty(), ...summary };
  },
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
