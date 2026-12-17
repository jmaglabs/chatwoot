import { reactive, shallowRef } from 'vue';
import ConversationVideoCallAPI from 'dashboard/api/conversationVideoCall';
import VideoCallPeer, {
  PEER_STATES,
  mediaErrorCode,
  openLocalMedia,
} from 'shared/helpers/VideoCallPeer';

// One video call per browser tab, shared by the header button and the floating panel
// (mounted once in App.vue), so the call goes on while the agent uses the conversation.

const state = reactive({
  active: false,
  conversationId: null,
  accountId: null,
  contactName: '',
  call: null,
  canReply: true,
  peerState: PEER_STATES.IDLE,
  error: null,
  audio: true,
  video: true,
  hasVideo: true,
  remoteMedia: { audio: true, video: true },
  minimized: false,
  connectedAt: null,
});

const localStream = shallowRef(null);
const remoteStream = shallowRef(null);
let peer = null;

const reset = () => {
  peer?.stop();
  peer = null;
  localStream.value = null;
  remoteStream.value = null;
  Object.assign(state, {
    active: false,
    conversationId: null,
    accountId: null,
    contactName: '',
    call: null,
    canReply: true,
    peerState: PEER_STATES.IDLE,
    error: null,
    audio: true,
    video: true,
    hasVideo: true,
    remoteMedia: { audio: true, video: true },
    minimized: false,
    connectedAt: null,
  });
};

const onPeerState = peerState => {
  state.peerState = peerState;
  if (peerState === PEER_STATES.CONNECTED && !state.connectedAt) {
    state.connectedAt = Date.now();
  }
};

const join = async ({ call, conversationId, accountId, contactName, user }) => {
  Object.assign(state, {
    active: true,
    call,
    conversationId,
    accountId,
    contactName,
    error: null,
    minimized: false,
    peerState: PEER_STATES.IDLE,
  });
  try {
    const stream = await openLocalMedia();
    if (!state.active || state.call?.id !== call.id) {
      stream.getTracks().forEach(track => track.stop());
      return;
    }
    localStream.value = stream;
    state.hasVideo = stream.getVideoTracks().length > 0;
    state.video = state.hasVideo;
    peer = new VideoCallPeer({
      role: 'agent',
      params: {
        call_id: call.id,
        user_id: user.id,
        pubsub_token: user.pubsub_token,
      },
      iceServers: call.ice_servers || [],
      websocketURL: window.chatwootConfig?.websocketURL || '',
      onState: onPeerState,
      onRemoteStream: stream_ => {
        remoteStream.value = stream_;
      },
      onRemoteMedia: media => {
        state.remoteMedia = { ...state.remoteMedia, ...media };
      },
    });
    peer.media = { audio: true, video: state.hasVideo };
    peer.start(stream);
  } catch (error) {
    state.error = mediaErrorCode(error);
    state.peerState = PEER_STATES.FAILED;
  }
};

const start = async ({ conversationId, accountId, contactName, user }) => {
  const { data } = await ConversationVideoCallAPI.start(conversationId);
  state.canReply = data.can_reply;
  await join({
    call: data.payload,
    conversationId,
    accountId,
    contactName,
    user,
  });
  return data;
};

const findOpen = async conversationId => {
  const { data } = await ConversationVideoCallAPI.show(conversationId);
  return data;
};

const hangUp = async () => {
  const conversationId = state.conversationId;
  peer?.end();
  reset();
  if (conversationId) {
    await ConversationVideoCallAPI.finish(conversationId).catch(() => {});
  }
};

// Leaves the call in this tab without closing the room (the agent can join again).
const leave = () => reset();

const sendLink = async () => {
  const { data } = await ConversationVideoCallAPI.sendLink(
    state.conversationId
  );
  state.call = data.payload;
  state.canReply = data.can_reply;
  return data.sent;
};

const toggle = kind => {
  if (!peer) return;
  state[kind] = !state[kind];
  peer.setMedia(kind, state[kind]);
};

export function useConversationVideoCall() {
  return {
    state,
    localStream,
    remoteStream,
    start,
    join,
    findOpen,
    hangUp,
    leave,
    sendLink,
    toggleAudio: () => toggle('audio'),
    toggleVideo: () => toggle('video'),
    toggleMinimized: () => {
      state.minimized = !state.minimized;
    },
  };
}

export { PEER_STATES };
