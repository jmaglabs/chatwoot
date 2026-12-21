import types from '../../../mutation-types';
import MessageApi from '../../../../api/inbox/message';
import { findMessage } from '../helpers';

const isSame = (one, other) => JSON.stringify(one) === JSON.stringify(other);

export default {
  updateMessageReactions({ commit }, { conversationId, messageId, reactions }) {
    commit(types.SET_MESSAGE_REACTIONS, {
      conversationId,
      messageId,
      reactions,
    });
  },

  // The company has one reaction on each message: a new one takes its place and no emoji removes it.
  // It shows at once; when it is refused, the previous one comes back.
  reactToMessage: async (
    { commit, state, rootGetters },
    { conversationId, messageId, emoji }
  ) => {
    const current = () =>
      findMessage(state, conversationId, messageId)?.reactions || [];
    const setReactions = reactions =>
      commit(types.SET_MESSAGE_REACTIONS, {
        conversationId,
        messageId,
        reactions,
      });
    const previous = current();
    const { id, available_name: name } = rootGetters.getCurrentUser;
    const optimistic = previous.filter(({ side }) => side !== 'business');
    if (emoji) optimistic.push({ side: 'business', emoji, user: { id, name } });
    setReactions(optimistic);

    try {
      const { data } = emoji
        ? await MessageApi.react(conversationId, messageId, emoji)
        : await MessageApi.removeReaction(conversationId, messageId);
      setReactions(data.reactions);
    } catch (error) {
      // A change that arrived meanwhile is newer than what was here before.
      if (isSame(current(), optimistic)) setReactions(previous);
      throw error;
    }
  },
};
