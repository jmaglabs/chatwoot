import { ref } from 'vue';
import { flushPromises, mount } from '@vue/test-utils';
import WebmailAPI from 'dashboard/api/webmail';
import { useRemoteFolders } from '../useRemoteFolders';

vi.mock('dashboard/api/webmail', () => ({
  default: { getRemoteFolders: vi.fn() },
}));

const response = (names, countsPending = false) => ({
  data: {
    payload: names.map(name => ({ id: name, name })),
    meta: { counts_pending: countsPending },
  },
});

const setup = async (inboxId = ref(7)) => {
  let result;
  const wrapper = mount({
    setup() {
      result = useRemoteFolders(inboxId);
      return () => null;
    },
  });
  await flushPromises();
  return { ...result, wrapper };
};

describe('useRemoteFolders', () => {
  beforeEach(() => {
    vi.useFakeTimers({ toFake: ['setTimeout', 'clearTimeout'] });
    WebmailAPI.getRemoteFolders.mockReset();
  });

  afterEach(() => vi.useRealTimers());

  it('shows the names first and asks for the counts after', async () => {
    WebmailAPI.getRemoteFolders
      .mockResolvedValueOnce(response(['Projetos'], true))
      .mockResolvedValueOnce(response(['Projetos', 'Notas']));
    const { folders } = await setup();

    expect(WebmailAPI.getRemoteFolders.mock.calls).toEqual([
      [{ inboxId: 7 }],
      [{ inboxId: 7, counts: true }],
    ]);
    expect(folders.value.map(folder => folder.name)).toEqual([
      'Projetos',
      'Notas',
    ]);
  });

  it('waits a few times for another request that is counting', async () => {
    WebmailAPI.getRemoteFolders.mockResolvedValue(response(['Projetos'], true));
    await setup();
    for (let round = 0; round < 5; round += 1) {
      vi.advanceTimersByTime(3000);
      // eslint-disable-next-line no-await-in-loop
      await flushPromises();
    }

    expect(WebmailAPI.getRemoteFolders).toHaveBeenCalledTimes(4);
  });

  it('keeps the folders when only the counts fail', async () => {
    WebmailAPI.getRemoteFolders
      .mockResolvedValueOnce(response(['Projetos'], true))
      .mockRejectedValueOnce(new Error('timeout'));
    const { folders, errorMessage } = await setup();

    expect(folders.value).toHaveLength(1);
    expect(errorMessage.value).toBe('');
  });

  it('tells the reason of a failure and recovers', async () => {
    WebmailAPI.getRemoteFolders.mockRejectedValueOnce({
      response: { status: 422, data: { error: 'O login venceu.' } },
    });
    const { errorMessage, folders, fetchRemoteFolders } = await setup();
    expect(errorMessage.value).toBe('O login venceu.');

    WebmailAPI.getRemoteFolders.mockResolvedValue(response(['Projetos']));
    await fetchRemoteFolders();
    expect(errorMessage.value).toBe('');
    expect(folders.value).toHaveLength(1);
  });

  it('never mixes the folders of two accounts', async () => {
    const inboxId = ref(7);
    let answerFirst;
    WebmailAPI.getRemoteFolders.mockReturnValueOnce(
      new Promise(resolve => {
        answerFirst = resolve;
      })
    );
    const { folders } = await setup(inboxId);

    WebmailAPI.getRemoteFolders.mockResolvedValue(response(['Vendas']));
    inboxId.value = 8;
    await flushPromises();
    answerFirst(response(['Suporte']));
    await flushPromises();
    expect(folders.value.map(folder => folder.name)).toEqual(['Vendas']);

    inboxId.value = null;
    await flushPromises();
    expect(folders.value).toEqual([]);
  });
});
