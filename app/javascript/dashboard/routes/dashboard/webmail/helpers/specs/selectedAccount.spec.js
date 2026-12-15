import {
  SELECTED_INBOX_STORE,
  getStoredInboxId,
  resolveInboxSelection,
  storeInboxId,
} from '../selectedAccount';

describe('webmail selected account helpers', () => {
  beforeEach(() => {
    window.localStorage.clear();
  });

  it('stores the selected inbox per user and account', () => {
    storeInboxId({ userId: 5, accountId: 1, inboxId: 9 });
    storeInboxId({ userId: 6, accountId: 1, inboxId: 3 });

    expect(getStoredInboxId({ userId: 5, accountId: 1 })).toBe(9);
    expect(getStoredInboxId({ userId: 6, accountId: 1 })).toBe(3);
    expect(getStoredInboxId({ userId: 5, accountId: 2 })).toBeNull();
    expect(
      JSON.parse(window.localStorage.getItem(SELECTED_INBOX_STORE))
    ).toEqual({ '5:1': 9, '6:1': 3 });
  });

  it('forgets the inbox when "all accounts" is selected', () => {
    storeInboxId({ userId: 5, accountId: 1, inboxId: 9 });
    storeInboxId({ userId: 5, accountId: 1, inboxId: null });
    expect(getStoredInboxId({ userId: 5, accountId: 1 })).toBeNull();
  });

  it('does nothing without user or account', () => {
    storeInboxId({ accountId: 1, inboxId: 9 });
    expect(window.localStorage.getItem(SELECTED_INBOX_STORE)).toBeNull();
    expect(getStoredInboxId({ accountId: 1 })).toBeNull();
  });

  describe('resolveInboxSelection', () => {
    it('keeps an accessible inbox from the URL', () => {
      expect(
        resolveInboxSelection({
          queryInboxId: 4,
          storedInboxId: 9,
          accessibleInboxIds: [4, 9],
        })
      ).toEqual({ inboxId: 4, redirect: false });
    });

    it('drops an inbox from the URL the user cannot access', () => {
      expect(
        resolveInboxSelection({ queryInboxId: 4, accessibleInboxIds: [9] })
      ).toEqual({ inboxId: null, redirect: true });
    });

    it('restores the remembered inbox when the URL has none', () => {
      expect(
        resolveInboxSelection({ storedInboxId: 9, accessibleInboxIds: [9] })
      ).toEqual({ inboxId: 9, redirect: true });
    });

    it('ignores a remembered inbox that is no longer accessible', () => {
      expect(
        resolveInboxSelection({ storedInboxId: 9, accessibleInboxIds: [1] })
      ).toEqual({ inboxId: null, redirect: false });
    });
  });
});
