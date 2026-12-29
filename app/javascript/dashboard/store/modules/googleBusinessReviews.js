import GoogleBusinessReviewsAPI from 'dashboard/api/googleBusinessReviews';

export const SET_GOOGLE_REVIEWS_SUMMARY = 'SET_GOOGLE_REVIEWS_SUMMARY';

const nothing = () => ({ available: false, awaiting: 0, negative_awaiting: 0 });

// Kept in Vuex because the side menu and the page of the reviews share it. Of
// one account: what another one had is never shown.
export const state = { accountId: null, summary: nothing() };

export const getters = {
  // Whether the account uses a Google Business profile.
  isAvailable: $state => $state.summary.available,
  getAwaitingCount: $state => $state.summary.awaiting,
  getNegativeAwaitingCount: $state => $state.summary.negative_awaiting,
};

export const actions = {
  async fetchSummary({ commit, state: $state, rootGetters }) {
    const accountId = rootGetters.getCurrentAccountId;
    if ($state.accountId !== accountId) {
      commit(SET_GOOGLE_REVIEWS_SUMMARY, { accountId, summary: nothing() });
    }
    try {
      const { data } = await GoogleBusinessReviewsAPI.getSummary();
      // The person changed to another account in the meantime.
      if ($state.accountId !== accountId) return;
      commit(SET_GOOGLE_REVIEWS_SUMMARY, { accountId, summary: data });
    } catch {
      // Offline: the last count stays.
    }
  },
};

export const mutations = {
  [SET_GOOGLE_REVIEWS_SUMMARY]($state, { accountId, summary }) {
    $state.accountId = accountId;
    $state.summary = summary;
  },
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
