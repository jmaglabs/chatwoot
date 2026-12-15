import WebmailAPI from 'dashboard/api/webmail';
import {
  actions,
  SET_WEBMAIL_ACCOUNTS,
  SET_WEBMAIL_UI_FLAG,
} from '../../webmail';

vi.mock('dashboard/api/webmail', () => ({
  default: { getAccounts: vi.fn() },
}));

describe('#webmail actions', () => {
  const commit = vi.fn();

  beforeEach(() => {
    commit.mockClear();
    WebmailAPI.getAccounts.mockReset();
  });

  it('stores the accounts returned by the API', async () => {
    const data = {
      payload: [{ id: 1, name: 'Sales', unread_count: 2 }],
      meta: { total_unread: 2, can_connect: true },
    };
    WebmailAPI.getAccounts.mockResolvedValue({ data });

    await actions.fetchAccounts({ commit });

    expect(commit.mock.calls).toEqual([
      [SET_WEBMAIL_UI_FLAG, { isFetching: true }],
      [SET_WEBMAIL_ACCOUNTS, data],
      [SET_WEBMAIL_UI_FLAG, { hasError: false }],
      [SET_WEBMAIL_UI_FLAG, { isFetching: false, hasFetched: true }],
    ]);
  });

  it('keeps the last list and flags the error when the request fails', async () => {
    WebmailAPI.getAccounts.mockRejectedValue(new Error('offline'));

    await actions.fetchAccounts({ commit });

    expect(commit).not.toHaveBeenCalledWith(
      SET_WEBMAIL_ACCOUNTS,
      expect.anything()
    );
    expect(commit).toHaveBeenCalledWith(SET_WEBMAIL_UI_FLAG, {
      hasError: true,
    });
    expect(commit).toHaveBeenLastCalledWith(SET_WEBMAIL_UI_FLAG, {
      isFetching: false,
      hasFetched: true,
    });
  });
});
