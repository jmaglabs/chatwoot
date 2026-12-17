import ConversationVideoCallAPI from 'dashboard/api/conversationVideoCall';
import VideoCallPeer, { openLocalMedia } from 'shared/helpers/VideoCallPeer';
import {
  useConversationVideoCall,
  PEER_STATES,
} from '../useConversationVideoCall';

vi.mock('dashboard/api/conversationVideoCall', () => ({
  default: {
    start: vi.fn(),
    show: vi.fn(),
    sendLink: vi.fn(),
    finish: vi.fn(),
  },
}));

vi.mock('shared/helpers/VideoCallPeer', async () => {
  const actual = await vi.importActual('shared/helpers/VideoCallPeer');
  const Peer = vi.fn(function FakePeer(options) {
    this.options = options;
    this.start = vi.fn();
    this.stop = vi.fn();
    this.end = vi.fn();
    this.setMedia = vi.fn();
  });
  return { ...actual, default: Peer, openLocalMedia: vi.fn() };
});

const call = {
  id: 7,
  link: 'https://chat.example.com/video-call/abc',
  ice_servers: [{ urls: 'stun:stun.example.com' }],
};
const user = { id: 3, pubsub_token: 'pubsub-fake' };
const stream = (video = true) => ({
  getTracks: () => [],
  getVideoTracks: () => (video ? [{}] : []),
});

describe('useConversationVideoCall', () => {
  const videoCall = useConversationVideoCall();

  beforeEach(() => {
    vi.clearAllMocks();
    videoCall.leave();
  });

  it('starts the room and joins it as the agent', async () => {
    ConversationVideoCallAPI.start.mockResolvedValue({
      data: { payload: call, created: true, can_reply: false },
    });
    openLocalMedia.mockResolvedValue(stream());

    await videoCall.start({
      conversationId: 12,
      accountId: 1,
      contactName: 'Contato Teste',
      user,
    });

    expect(ConversationVideoCallAPI.start).toHaveBeenCalledWith(12);
    expect(videoCall.state).toMatchObject({
      active: true,
      conversationId: 12,
      canReply: false,
      hasVideo: true,
    });
    const peer = VideoCallPeer.mock.instances[0];
    expect(peer.options).toMatchObject({
      role: 'agent',
      params: { call_id: 7, user_id: 3, pubsub_token: 'pubsub-fake' },
      iceServers: call.ice_servers,
    });
    expect(peer.start).toHaveBeenCalled();

    peer.options.onState(PEER_STATES.CONNECTED);
    expect(videoCall.state.connectedAt).not.toBeNull();
  });

  it('reports a denied camera without opening the peer', async () => {
    openLocalMedia.mockRejectedValue(
      Object.assign(new Error('x'), { name: 'NotAllowedError' })
    );

    await videoCall.join({ call, conversationId: 12, accountId: 1, user });

    expect(videoCall.state.error).toBe('PERMISSION');
    expect(videoCall.state.peerState).toBe(PEER_STATES.FAILED);
    expect(VideoCallPeer).not.toHaveBeenCalled();
  });

  it('runs audio only when there is no camera and toggles the mic', async () => {
    openLocalMedia.mockResolvedValue(stream(false));
    await videoCall.join({ call, conversationId: 12, accountId: 1, user });

    expect(videoCall.state.hasVideo).toBe(false);
    expect(videoCall.state.video).toBe(false);

    videoCall.toggleAudio();
    expect(videoCall.state.audio).toBe(false);
    expect(VideoCallPeer.mock.instances[0].setMedia).toHaveBeenCalledWith(
      'audio',
      false
    );
  });

  it('hangs up: closes the peer, the room and the panel', async () => {
    openLocalMedia.mockResolvedValue(stream());
    ConversationVideoCallAPI.finish.mockResolvedValue({});
    await videoCall.join({ call, conversationId: 12, accountId: 1, user });
    const peer = VideoCallPeer.mock.instances[0];

    await videoCall.hangUp();

    expect(peer.end).toHaveBeenCalled();
    expect(ConversationVideoCallAPI.finish).toHaveBeenCalledWith(12);
    expect(videoCall.state.active).toBe(false);
  });

  it('sends the link again and keeps the window state', async () => {
    openLocalMedia.mockResolvedValue(stream());
    await videoCall.join({ call, conversationId: 12, accountId: 1, user });
    ConversationVideoCallAPI.sendLink.mockResolvedValue({
      data: {
        payload: { ...call, link_sent: true },
        sent: true,
        can_reply: true,
      },
    });

    await expect(videoCall.sendLink()).resolves.toBe(true);
    expect(videoCall.state.call.link_sent).toBe(true);
  });
});
