import crmFollowupsAPI from '../crmFollowups';
import ApiClient from '../ApiClient';

describe('#CrmFollowupsAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };
  const base = '/api/v1/accounts/7/crm/followup_flows';
  const conversationBase = '/api/v1/accounts/7/conversations/31';

  beforeEach(() => {
    window.axios = axiosMock;
    window.history.pushState({}, '', '/app/accounts/7/crm/followups');
    vi.clearAllMocks();
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', '/');
  });

  it('is an account scoped client for the follow-up flows', () => {
    expect(crmFollowupsAPI).toBeInstanceOf(ApiClient);
    expect(crmFollowupsAPI.url).toBe(base);
  });

  it('lists, shows, creates, updates and deletes flows', () => {
    crmFollowupsAPI.get();
    crmFollowupsAPI.show(4);
    crmFollowupsAPI.create({ name: 'Sem resposta' });
    crmFollowupsAPI.update(4, { active: true });
    crmFollowupsAPI.delete(4);

    expect(axiosMock.get).toHaveBeenCalledWith(base);
    expect(axiosMock.get).toHaveBeenCalledWith(`${base}/4`);
    expect(axiosMock.post).toHaveBeenCalledWith(base, { name: 'Sem resposta' });
    expect(axiosMock.patch).toHaveBeenCalledWith(`${base}/4`, {
      active: true,
    });
    expect(axiosMock.delete).toHaveBeenCalledWith(`${base}/4`);
  });

  it('duplicates a flow and lists its runs', () => {
    crmFollowupsAPI.duplicate(4);
    crmFollowupsAPI.getRuns(4);

    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/4/duplicate`);
    expect(axiosMock.get).toHaveBeenCalledWith(`${base}/4/runs`);
  });

  it('lists the queue and changes one of its follow-ups', () => {
    const queue = '/api/v1/accounts/7/crm/followup_runs';
    crmFollowupsAPI.getQueue({ page: 2, situation: 'paused' });
    crmFollowupsAPI.changeQueueRun(9, 'pause');

    expect(axiosMock.get).toHaveBeenCalledWith(queue, {
      params: { page: 2, situation: 'paused' },
    });
    expect(axiosMock.post).toHaveBeenCalledWith(`${queue}/9/pause`);
  });

  it('lists, starts and changes the follow-ups of a conversation', () => {
    crmFollowupsAPI.getConversationRuns(31);
    crmFollowupsAPI.startConversationRun(31, 4);
    crmFollowupsAPI.changeConversationRun(31, 9, 'cancel');

    expect(axiosMock.get).toHaveBeenCalledWith(
      `${conversationBase}/crm_followup_runs`
    );
    expect(axiosMock.post).toHaveBeenCalledWith(
      `${conversationBase}/crm_followup_runs`,
      { flow_id: 4 }
    );
    expect(axiosMock.post).toHaveBeenCalledWith(
      `${conversationBase}/crm_followup_runs/9/cancel`
    );
  });
});
