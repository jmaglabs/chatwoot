import WebmailAPI from 'dashboard/api/webmail';

export const SET_WEBMAIL_ACCOUNTS = 'SET_WEBMAIL_ACCOUNTS';
export const SET_WEBMAIL_UI_FLAG = 'SET_WEBMAIL_UI_FLAG';

// Email accounts (email inboxes) the current user can open in the mailbox.
// Kept in Vuex because the sidebar badge and the mailbox page share them.
export const state = {
  accounts: [],
  meta: { totalUnread: 0, canConnect: false },
  uiFlags: { isFetching: false, hasFetched: false, hasError: false },
};

export const getters = {
  getAccounts: $state => $state.accounts,
  getAccount: $state => id =>
    $state.accounts.find(account => account.id === Number(id)) || null,
  getTotalUnread: $state => $state.meta.totalUnread,
  getCanConnect: $state => $state.meta.canConnect,
  getUIFlags: $state => $state.uiFlags,
};

export const actions = {
  async fetchAccounts({ commit }) {
    commit(SET_WEBMAIL_UI_FLAG, { isFetching: true });
    try {
      const { data } = await WebmailAPI.getAccounts();
      commit(SET_WEBMAIL_ACCOUNTS, data);
      commit(SET_WEBMAIL_UI_FLAG, { hasError: false });
    } catch (error) {
      // The last known list stays on screen; the page shows the error.
      commit(SET_WEBMAIL_UI_FLAG, { hasError: true });
    } finally {
      commit(SET_WEBMAIL_UI_FLAG, { isFetching: false, hasFetched: true });
    }
  },
};

export const mutations = {
  [SET_WEBMAIL_ACCOUNTS]($state, { payload = [], meta = {} } = {}) {
    $state.accounts = payload;
    $state.meta = {
      totalUnread: meta.total_unread || 0,
      canConnect: !!meta.can_connect,
    };
  },
  [SET_WEBMAIL_UI_FLAG]($state, flags) {
    $state.uiFlags = { ...$state.uiFlags, ...flags };
  },
};

export default {
  namespaced: true,
  state,
  getters,
  actions,
  mutations,
};
