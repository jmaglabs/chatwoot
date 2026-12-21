import MessageApi from '../../../../api/inbox/message';
import { useAlert } from 'dashboard/composables';
import { recheckBlacklist } from 'dashboard/composables/useContactBlacklist';
import actions from '../../conversations/actions';

vi.mock('../../../../api/inbox/message', () => ({
  default: { create: vi.fn() },
}));
vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/composables/useContactBlacklist', () => ({
  recheckBlacklist: vi.fn(),
}));

describe('#sendMessageWithData refused by the server', () => {
  const message = { id: 'temp', conversation_id: 7, content: 'Hi' };
  const state = {
    allConversations: [
      { id: 6, meta: { sender: { id: 60 } } },
      { id: 7, meta: { sender: { id: 70 } } },
    ],
  };
  const send = () =>
    actions.sendMessageWithData({ commit: vi.fn(), state }, message);

  beforeEach(() => vi.clearAllMocks());

  it('says why and checks the blacklist again', async () => {
    const error = {
      response: { status: 422, data: { error: 'Contact in the blacklist' } },
    };
    MessageApi.create.mockRejectedValue(error);

    await expect(send()).rejects.toBe(error);
    expect(useAlert).toHaveBeenCalledWith('Contact in the blacklist');
    expect(recheckBlacklist).toHaveBeenCalledWith(70);
  });

  it('keeps quiet on a connection failure', async () => {
    const error = new Error('Network Error');
    MessageApi.create.mockRejectedValue(error);

    await expect(send()).rejects.toBe(error);
    expect(useAlert).not.toHaveBeenCalled();
    expect(recheckBlacklist).not.toHaveBeenCalled();
  });
});
