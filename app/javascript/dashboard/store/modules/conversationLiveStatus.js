// Live state of each conversation for the team, sent over ActionCable:
// who else has it open (conversation.viewers) and what the AI agent is doing
// in it (conversation.ai_activity: reading, tool or typing, with expires_at).
const state = {
  viewers: {},
  aiActivity: {},
};

export const getters = {
  getViewers: $state => id => $state.viewers[Number(id)] || [],
  getAiActivity: $state => id => $state.aiActivity[Number(id)] || null,
};

export const actions = {
  setViewers: ({ commit }, { conversationId, viewers }) => {
    commit('SET_CONVERSATION_VIEWERS', { conversationId, viewers });
  },
  setAiActivity: ({ commit }, { conversationId, activity }) => {
    commit('SET_CONVERSATION_AI_ACTIVITY', { conversationId, activity });
  },
};

export const mutations = {
  SET_CONVERSATION_VIEWERS($state, { conversationId, viewers }) {
    $state.viewers = { ...$state.viewers, [conversationId]: viewers || [] };
  },
  SET_CONVERSATION_AI_ACTIVITY($state, { conversationId, activity }) {
    const records = { ...$state.aiActivity };
    if (activity) records[conversationId] = activity;
    else delete records[conversationId];
    $state.aiActivity = records;
  },
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
