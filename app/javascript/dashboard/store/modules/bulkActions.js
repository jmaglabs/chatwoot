import types from '../mutation-types';
import BulkActionsAPI from '../../api/bulkActions';

// Big selections ("Selecionar todas") go to the server in parts, one after the other,
// so no request carries thousands of ids and the screen shows how far it got.
export const BULK_BATCH_SIZE = 250;

export const chunkIds = (ids, size = BULK_BATCH_SIZE) => {
  const chunks = [];
  for (let index = 0; index < ids.length; index += size) {
    chunks.push(ids.slice(index, index + size));
  }
  return chunks;
};

// Adds up what the server answered for each part: { updated, refused: { reason: count } }.
const addOutcome = (total, data, batch) => {
  total.updated += data?.updated ?? [].concat(batch ?? []).length;
  Object.entries(data?.refused || {}).forEach(([reason, count]) => {
    total.refused[reason] = (total.refused[reason] || 0) + count;
  });
};

export const state = {
  selectedConversationIds: [],
  // Set when the whole list was selected, not only the loaded pages: { count, truncated, limit }.
  wholeList: null,
  // While a big action is sent: { done, total }.
  progress: null,
  uiFlags: {
    isUpdating: false,
  },
};

export const getters = {
  getUIFlags(_state) {
    return _state.uiFlags;
  },
  getSelectedConversationIds(_state) {
    return _state.selectedConversationIds;
  },
  getSelectedConversationIdSet(_state) {
    return new Set(_state.selectedConversationIds);
  },
  getWholeList(_state) {
    return _state.wholeList;
  },
  getProgress(_state) {
    return _state.progress;
  },
};

export const actions = {
  process: async function processAction({ commit }, payload = {}) {
    const { ids, ...rest } = payload;
    const inParts = Array.isArray(ids) && ids.length > BULK_BATCH_SIZE;
    const batches = inParts ? chunkIds(ids) : [ids];
    commit(types.SET_BULK_ACTIONS_FLAG, { isUpdating: true });
    if (inParts)
      commit(types.SET_BULK_PROGRESS, { done: 0, total: ids.length });
    const outcome = { updated: 0, refused: {} };
    try {
      let done = 0;
      // eslint-disable-next-line no-restricted-syntax
      for (const batch of batches) {
        // One part at a time keeps the order and the load on the server low.
        // eslint-disable-next-line no-await-in-loop
        const response = await BulkActionsAPI.create({ ...rest, ids: batch });
        addOutcome(outcome, response?.data, batch);
        if (inParts) {
          done += batch.length;
          commit(types.SET_BULK_PROGRESS, { done, total: ids.length });
        }
      }
      return outcome;
    } catch (error) {
      throw new Error(error);
    } finally {
      commit(types.SET_BULK_ACTIONS_FLAG, { isUpdating: false });
      if (inParts) commit(types.SET_BULK_PROGRESS, null);
    }
  },
  setSelectedConversationIds({ commit }, id) {
    commit(types.SET_SELECTED_CONVERSATION_IDS, id);
  },
  removeSelectedConversationIds({ commit }, id) {
    commit(types.REMOVE_SELECTED_CONVERSATION_IDS, id);
  },
  clearSelectedConversationIds({ commit }) {
    commit(types.CLEAR_SELECTED_CONVERSATION_IDS);
  },
  selectWholeList({ commit }, { ids, count, truncated, limit }) {
    commit(types.SET_SELECTED_CONVERSATION_IDS, ids);
    commit(types.SET_BULK_WHOLE_LIST, { count, truncated, limit });
  },
  setProgress({ commit }, progress) {
    commit(types.SET_BULK_PROGRESS, progress);
  },
};

export const mutations = {
  [types.SET_BULK_ACTIONS_FLAG](_state, data) {
    _state.uiFlags = {
      ..._state.uiFlags,
      ...data,
    };
  },
  [types.SET_SELECTED_CONVERSATION_IDS](_state, ids) {
    // Check if ids is an array, if not, convert it to an array
    const idsArray = Array.isArray(ids) ? ids : [ids];

    // Concatenate the new IDs ensuring no duplicates
    _state.selectedConversationIds = [
      ...new Set([..._state.selectedConversationIds, ...idsArray]),
    ];
  },
  [types.REMOVE_SELECTED_CONVERSATION_IDS](_state, id) {
    _state.selectedConversationIds = _state.selectedConversationIds.filter(
      item => item !== id
    );
    // Leaving one out means it is no longer the whole list.
    _state.wholeList = null;
  },
  [types.CLEAR_SELECTED_CONVERSATION_IDS](_state) {
    _state.selectedConversationIds = [];
    _state.wholeList = null;
  },
  [types.SET_BULK_WHOLE_LIST](_state, wholeList) {
    _state.wholeList = wholeList;
  },
  [types.SET_BULK_PROGRESS](_state, progress) {
    _state.progress = progress;
  },
};

export default {
  namespaced: true,
  actions,
  state,
  getters,
  mutations,
};
