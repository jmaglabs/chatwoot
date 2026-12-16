import WebmailAPI from 'dashboard/api/webmail';
import { useMailboxList } from '../useMailboxList';

vi.mock('dashboard/api/webmail', () => ({
  default: { getThreads: vi.fn() },
}));

const deferred = () => {
  let resolve;
  let reject;
  const promise = new Promise((res, rej) => {
    resolve = res;
    reject = rej;
  });
  return { promise, resolve, reject };
};

const response = (payload, meta = {}) => ({
  data: { payload, meta: { total: payload.length, page: 1, ...meta } },
});

describe('useMailboxList', () => {
  it('loads the threads and the pagination of a folder', async () => {
    WebmailAPI.getThreads.mockResolvedValue(
      response([{ id: 1 }, { id: 2 }], { total: 128, page: 2, per_page: 25 })
    );
    const list = useMailboxList();

    await list.fetchThreads({ folder: 'inbox', inboxId: 4, page: 2 });

    expect(WebmailAPI.getThreads).toHaveBeenCalledWith({
      folder: 'inbox',
      inboxId: 4,
      page: 2,
    });
    expect(list.threads.value).toEqual([{ id: 1 }, { id: 2 }]);
    expect(list.meta.value).toEqual({ total: 128, page: 2, perPage: 25 });
    expect(list.isLoading.value).toBe(false);
    expect(list.hasLoaded.value).toBe(true);
  });

  it('only applies the answer of the latest request', async () => {
    const slow = deferred();
    const fast = deferred();
    WebmailAPI.getThreads
      .mockReturnValueOnce(slow.promise)
      .mockReturnValueOnce(fast.promise);
    const list = useMailboxList();

    const first = list.fetchThreads({ folder: 'inbox' });
    const second = list.fetchThreads({ folder: 'sent' });
    fast.resolve(response([{ id: 9 }]));
    await second;
    slow.resolve(response([{ id: 1 }]));
    await first;

    expect(list.threads.value).toEqual([{ id: 9 }]);
    expect(list.isLoading.value).toBe(false);
  });

  it('clears the rows and flags the error when loading fails', async () => {
    WebmailAPI.getThreads.mockResolvedValueOnce(response([{ id: 1 }]));
    const list = useMailboxList();
    await list.fetchThreads({ folder: 'inbox' });

    WebmailAPI.getThreads.mockRejectedValueOnce(new Error('offline'));
    await list.fetchThreads({ folder: 'inbox' });

    expect(list.threads.value).toEqual([]);
    expect(list.hasError.value).toBe(true);
    expect(list.isLoading.value).toBe(false);
  });

  it('keeps the rows when a silent refresh fails', async () => {
    WebmailAPI.getThreads.mockResolvedValueOnce(response([{ id: 1 }]));
    const list = useMailboxList();
    await list.fetchThreads({ folder: 'inbox' });

    WebmailAPI.getThreads.mockRejectedValueOnce(new Error('offline'));
    const refresh = list.fetchThreads({ folder: 'inbox' }, { silent: true });
    expect(list.isLoading.value).toBe(false);
    await refresh;

    expect(list.threads.value).toEqual([{ id: 1 }]);
    expect(list.hasError.value).toBe(false);
  });

  it('patches loaded threads in place', async () => {
    WebmailAPI.getThreads.mockResolvedValueOnce(
      response([
        { id: 1, unread: true },
        { id: 2, unread: true },
      ])
    );
    const list = useMailboxList();
    await list.fetchThreads({ folder: 'inbox' });

    list.updateThreads(['2'], { unread: false });

    expect(list.threads.value).toEqual([
      { id: 1, unread: true },
      { id: 2, unread: false },
    ]);
  });
});
