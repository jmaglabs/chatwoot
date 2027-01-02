import ConversationApi from '../../../../api/inbox/conversation';
import {
  actions,
  getters,
  mutations,
  SET_CONVERSATION_ACTIVE_COUNT,
} from '../../conversationActiveCount';

vi.mock('../../../../api/inbox/conversation', () => ({
  default: { meta: vi.fn() },
}));

const answer = total => ({ data: { meta: { all_count: total } } });

describe('conversationActiveCount', () => {
  const commit = vi.fn();

  beforeEach(() => vi.clearAllMocks());

  it('asks the server to count the open and pending conversations', async () => {
    ConversationApi.meta.mockResolvedValue(answer(12));
    await actions.fetch({ commit });

    expect(ConversationApi.meta).toHaveBeenCalledWith({ status: 'active' });
    expect(commit).toHaveBeenCalledWith(SET_CONVERSATION_ACTIVE_COUNT, 12);
  });

  it('keeps the last number when the request fails', async () => {
    ConversationApi.meta.mockRejectedValue(new Error('offline'));
    await actions.fetch({ commit });

    expect(commit).not.toHaveBeenCalled();
  });

  it('ignores an answer that arrives after a newer one', async () => {
    let answerFirst;
    ConversationApi.meta
      .mockReturnValueOnce(
        new Promise(resolve => {
          answerFirst = resolve;
        })
      )
      .mockResolvedValueOnce(answer(3));
    const first = actions.fetch({ commit });
    await actions.fetch({ commit });
    answerFirst(answer(9));
    await first;

    expect(commit.mock.calls).toEqual([[SET_CONVERSATION_ACTIVE_COUNT, 3]]);
  });

  it('stores the number', () => {
    const state = { count: 0 };
    mutations[SET_CONVERSATION_ACTIVE_COUNT](state, 4);

    expect(getters.getCount(state)).toBe(4);
  });
});
