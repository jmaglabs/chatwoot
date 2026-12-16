import {
  mutations,
  SET_WEBMAIL_ACCOUNTS,
  SET_WEBMAIL_UI_FLAG,
} from '../../webmail';

const buildState = () => ({
  accounts: [],
  meta: { totalUnread: 0, canConnect: false },
  uiFlags: { isFetching: false, hasFetched: false, hasError: false },
});

describe('#webmail mutations', () => {
  it('sets the accounts and normalizes the meta', () => {
    const state = buildState();
    mutations[SET_WEBMAIL_ACCOUNTS](state, {
      payload: [{ id: 1, name: 'Sales' }],
      meta: { total_unread: 5, can_connect: true },
    });

    expect(state.accounts).toEqual([{ id: 1, name: 'Sales' }]);
    expect(state.meta).toEqual({ totalUnread: 5, canConnect: true });
  });

  it('falls back to empty values when the response has no meta', () => {
    const state = buildState();
    state.meta = { totalUnread: 3, canConnect: true };
    mutations[SET_WEBMAIL_ACCOUNTS](state, {});

    expect(state.accounts).toEqual([]);
    expect(state.meta).toEqual({ totalUnread: 0, canConnect: false });
  });

  it('merges ui flags', () => {
    const state = buildState();
    mutations[SET_WEBMAIL_UI_FLAG](state, { isFetching: true });

    expect(state.uiFlags).toEqual({
      isFetching: true,
      hasFetched: false,
      hasError: false,
    });
  });
});
