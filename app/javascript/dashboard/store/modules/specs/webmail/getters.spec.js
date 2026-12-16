import { getters } from '../../webmail';

const state = {
  accounts: [
    { id: 1, name: 'Sales', unread_count: 2 },
    { id: 2, name: 'Support', unread_count: 0 },
  ],
  meta: { totalUnread: 2, canConnect: true },
  uiFlags: { isFetching: false, hasFetched: true, hasError: false },
};

describe('#webmail getters', () => {
  it('returns the accounts and meta', () => {
    expect(getters.getAccounts(state)).toEqual(state.accounts);
    expect(getters.getTotalUnread(state)).toBe(2);
    expect(getters.getCanConnect(state)).toBe(true);
    expect(getters.getUIFlags(state)).toEqual(state.uiFlags);
  });

  it('finds an account by id, also from a route string', () => {
    expect(getters.getAccount(state)('2')).toEqual(state.accounts[1]);
    expect(getters.getAccount(state)(9)).toBeNull();
  });
});
