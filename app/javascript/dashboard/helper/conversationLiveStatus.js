// Texts and checks of the live state of a conversation (who is viewing, what
// the AI is doing, someone else answering), kept apart so they are testable.

const AI_STATE_KEYS = {
  reading: 'CONVERSATION.LIVE_STATUS.AI.READING',
  tool: 'CONVERSATION.LIVE_STATUS.AI.TOOL',
  typing: 'CONVERSATION.LIVE_STATUS.AI.TYPING',
};

const AI_LIST_KEYS = {
  reading: 'CONVERSATION.LIVE_STATUS.LIST.READING',
  tool: 'CONVERSATION.LIVE_STATUS.LIST.TOOL',
  typing: 'CONVERSATION.LIVE_STATUS.LIST.TYPING',
};

const nameOf = user => user?.available_name || user?.name || '';

// Still on: the backend sends expires_at (unix seconds); a job that died never
// sends "off", so the dashboard drops it by itself.
export const isAiActivityActive = (activity, nowMs = Date.now()) =>
  !!activity &&
  !!AI_STATE_KEYS[activity.state] &&
  Number(activity.expires_at) * 1000 > nowMs;

export const aiActivityText = (activity, { list = false } = {}) => {
  if (!activity) return null;
  const key = (list ? AI_LIST_KEYS : AI_STATE_KEYS)[activity.state];
  if (!key) return null;
  if (activity.state === 'tool' && !list && !activity.tool) {
    return [AI_STATE_KEYS.typing, {}];
  }
  return [key, { tool: activity.tool || '' }];
};

// Other people (never yourself) who have the conversation open.
export const otherViewers = (viewers = [], currentUserId = null) =>
  viewers.filter(viewer => Number(viewer.id) !== Number(currentUserId));

export const viewersText = (viewers = []) => {
  const [first, second] = viewers;
  if (!first) return null;
  if (viewers.length === 1) {
    return ['CONVERSATION.LIVE_STATUS.VIEWERS.ONE', { user: nameOf(first) }];
  }
  if (viewers.length === 2) {
    return [
      'CONVERSATION.LIVE_STATUS.VIEWERS.TWO',
      { user: nameOf(first), secondUser: nameOf(second) },
    ];
  }
  return [
    'CONVERSATION.LIVE_STATUS.VIEWERS.MULTIPLE',
    { user: nameOf(first), count: viewers.length - 1 },
  ];
};

const OUTGOING = 1;
const TEMPLATE = 3;

// Why a reply about to be sent may clash with someone else, or null:
// - another person, the AI or anything else answered after you started writing;
// - another person is typing a reply now;
// - the AI is working on this conversation now.
// Private notes never clash: the customer does not see them.
export const concurrentReplyWarning = ({
  messages = [],
  currentUserId,
  composeStartedAt,
  typingUsers = [],
  aiActivity = null,
  isPrivate = false,
  nowMs = Date.now(),
}) => {
  if (isPrivate) return null;

  if (composeStartedAt) {
    const reply = [...messages]
      .reverse()
      .find(
        message =>
          [OUTGOING, TEMPLATE].includes(message.message_type) &&
          !message.private &&
          message.created_at >= composeStartedAt &&
          !(
            message.sender?.type === 'user' &&
            Number(message.sender?.id) === Number(currentUserId)
          )
      );
    if (reply) {
      if (reply.sender?.type === 'user') {
        return [
          'CONVERSATION.LIVE_STATUS.CONFIRM.REPLIED',
          { user: nameOf(reply.sender) },
        ];
      }
      if (reply.sender?.type === 'agent_bot') {
        return ['CONVERSATION.LIVE_STATUS.CONFIRM.AI_REPLIED', {}];
      }
      return ['CONVERSATION.LIVE_STATUS.CONFIRM.OTHER_REPLIED', {}];
    }
  }

  const typing = typingUsers.find(
    user => user.type === 'user' && Number(user.id) !== Number(currentUserId)
  );
  if (typing) {
    return [
      'CONVERSATION.LIVE_STATUS.CONFIRM.TYPING',
      { user: nameOf(typing) },
    ];
  }

  if (isAiActivityActive(aiActivity, nowMs)) {
    return ['CONVERSATION.LIVE_STATUS.CONFIRM.AI_WORKING', {}];
  }
  return null;
};
