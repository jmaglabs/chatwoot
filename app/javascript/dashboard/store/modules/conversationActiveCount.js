import ConversationApi from '../../api/inbox/conversation';
import { ACTIVE_STATUS_FILTER } from '../../helper/pendingRule';

export const SET_CONVERSATION_ACTIVE_COUNT = 'SET_CONVERSATION_ACTIVE_COUNT';

// The number of "Todas as conversas" on the menu: the open and the pending
// conversations of that list together. The server only counts them, with the
// permissions of the list, without groups, emails and phone calls.
export const state = {
  count: 0,
};

export const getters = {
  getCount: $state => $state.count,
};

// An answer that arrives after a newer one is old news.
let lastRequest = 0;
let lastAnswered = 0;

export const actions = {
  async fetch({ commit }) {
    lastRequest += 1;
    const request = lastRequest;
    try {
      const {
        data: { meta },
      } = await ConversationApi.meta({ status: ACTIVE_STATUS_FILTER });
      if (request < lastAnswered) return;
      lastAnswered = request;
      commit(SET_CONVERSATION_ACTIVE_COUNT, meta.all_count);
    } catch {
      // Keeps the last number.
    }
  },
};

export const mutations = {
  [SET_CONVERSATION_ACTIVE_COUNT]($state, count) {
    $state.count = Number(count) || 0;
  },
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
