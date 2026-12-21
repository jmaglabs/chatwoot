import MessageApi from '../../../../api/inbox/message';
import { mutations } from '../../conversations';
import actions from '../../conversations/actions/messageReactionActions';

vi.mock('../../../../api/inbox/message', () => ({
  default: { react: vi.fn(), removeReaction: vi.fn() },
}));

const CUSTOMER = { side: 'customer', emoji: '🙏', user: null };
const ours = emoji => ({
  side: 'business',
  emoji,
  user: { id: 7, name: 'Ana Teste' },
});

describe('#messageReactionActions', () => {
  let state;
  const message = () => state.allConversations[0].messages[0];
  const commit = (type, payload) => mutations[type](state, payload);
  const react = emoji =>
    actions.reactToMessage(
      {
        commit,
        state,
        rootGetters: { getCurrentUser: { id: 7, available_name: 'Ana Teste' } },
      },
      { conversationId: 4, messageId: 9, emoji }
    );

  beforeEach(() => {
    vi.clearAllMocks();
    state = {
      allConversations: [
        { id: 4, messages: [{ id: 9, reactions: [CUSTOMER, ours('👍')] }] },
      ],
    };
  });

  it('shows the new reaction at once and keeps the answer of the server', async () => {
    const saved = [CUSTOMER, { ...ours('❤️'), saved: true }];
    MessageApi.react.mockResolvedValue({ data: { reactions: saved } });

    const sending = react('❤️');
    expect(message().reactions).toEqual([CUSTOMER, ours('❤️')]);
    await sending;
    expect(MessageApi.react).toHaveBeenCalledWith(4, 9, '❤️');
    expect(message().reactions).toEqual(saved);
  });

  it('removes the reaction of the company and leaves the one of the customer', async () => {
    MessageApi.removeReaction.mockResolvedValue({
      data: { reactions: [CUSTOMER] },
    });
    await react('');
    expect(MessageApi.removeReaction).toHaveBeenCalledWith(4, 9);
    expect(MessageApi.react).not.toHaveBeenCalled();
    expect(message().reactions).toEqual([CUSTOMER]);
  });

  it('goes back to the previous reaction when it is refused', async () => {
    const refusal = new Error('refused');
    MessageApi.react.mockRejectedValue(refusal);
    await expect(react('😂')).rejects.toBe(refusal);
    expect(message().reactions).toEqual([CUSTOMER, ours('👍')]);
  });

  it('keeps a change that arrived while the refused one was on its way', async () => {
    MessageApi.react.mockImplementation(async () => {
      actions.updateMessageReactions(
        { commit },
        { conversationId: 4, messageId: 9, reactions: [ours('😮')] }
      );
      throw new Error('refused');
    });
    await expect(react('😂')).rejects.toThrow();
    expect(message().reactions).toEqual([ours('😮')]);
  });

  it('ignores a message that is not on the screen', () => {
    const change = ids =>
      actions.updateMessageReactions({ commit }, { reactions: [], ...ids });
    change({ conversationId: 5, messageId: 9 });
    change({ conversationId: 4, messageId: 1 });
    expect(message().reactions).toHaveLength(2);
  });
});
