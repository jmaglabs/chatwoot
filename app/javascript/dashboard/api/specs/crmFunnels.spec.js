import crmFunnelsAPI from '../crmFunnels';
import ApiClient from '../ApiClient';

describe('#CrmFunnelsAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };
  const base = '/api/v1/accounts/7';
  const funnelUrl = `${base}/crm/funnels/3`;

  beforeEach(() => {
    window.axios = axiosMock;
    window.history.pushState({}, '', '/app/accounts/7/crm/funnels/3');
    vi.clearAllMocks();
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', '/');
  });

  it('is an account scoped client for the funnels', () => {
    expect(crmFunnelsAPI).toBeInstanceOf(ApiClient);
    expect(crmFunnelsAPI.url).toBe(`${base}/crm/funnels`);
  });

  it('manages stages, including the move target on delete and the reorder', () => {
    crmFunnelsAPI.createStage(3, { name: 'Proposta' });
    crmFunnelsAPI.updateStage(3, 9, { kind: 'won' });
    crmFunnelsAPI.deleteStage(3, 9, 10);
    crmFunnelsAPI.reorderStages(3, [10, 9]);

    expect(axiosMock.post).toHaveBeenCalledWith(`${funnelUrl}/stages`, {
      name: 'Proposta',
    });
    expect(axiosMock.patch).toHaveBeenCalledWith(`${funnelUrl}/stages/9`, {
      kind: 'won',
    });
    expect(axiosMock.delete).toHaveBeenCalledWith(`${funnelUrl}/stages/9`, {
      params: { move_to_stage_id: 10 },
    });
    expect(axiosMock.post).toHaveBeenCalledWith(`${funnelUrl}/stages/reorder`, {
      stage_ids: [10, 9],
    });
  });

  it('replaces the members and inboxes of a funnel', () => {
    crmFunnelsAPI.updateMembers(3, [1, 2]);
    crmFunnelsAPI.updateInboxes(3, []);

    expect(axiosMock.patch).toHaveBeenCalledWith(`${funnelUrl}/members`, {
      user_ids: [1, 2],
    });
    expect(axiosMock.patch).toHaveBeenCalledWith(`${funnelUrl}/inboxes`, {
      inbox_ids: [],
    });
  });

  it('loads the board with filters and the metrics for a period', () => {
    const signal = new AbortController().signal;
    crmFunnelsAPI.getTasks(3, { q: 'ana', mine: true }, signal);
    crmFunnelsAPI.getMetrics(3, 7, signal);

    expect(axiosMock.get).toHaveBeenCalledWith(`${funnelUrl}/tasks`, {
      params: { q: 'ana', mine: true },
      signal,
    });
    expect(axiosMock.get).toHaveBeenCalledWith(`${funnelUrl}/metrics`, {
      params: { days: 7 },
      signal,
    });
  });

  it('creates, updates, moves and deletes cards', () => {
    crmFunnelsAPI.createTask(3, { title: 'Novo', stage_id: 4 });
    crmFunnelsAPI.updateTask(3, 5, { priority: 'high' });
    crmFunnelsAPI.moveTask(3, 5, { stageId: 4, position: 2 });
    crmFunnelsAPI.deleteTask(3, 5);

    expect(axiosMock.post).toHaveBeenCalledWith(`${funnelUrl}/tasks`, {
      title: 'Novo',
      stage_id: 4,
    });
    expect(axiosMock.patch).toHaveBeenCalledWith(`${funnelUrl}/tasks/5`, {
      priority: 'high',
    });
    expect(axiosMock.post).toHaveBeenCalledWith(`${funnelUrl}/tasks/5/move`, {
      stage_id: 4,
      position: 2,
    });
    expect(axiosMock.delete).toHaveBeenCalledWith(`${funnelUrl}/tasks/5`);
  });

  it('lists and adds the funnel cards of a conversation', () => {
    crmFunnelsAPI.getConversationTasks(42);
    crmFunnelsAPI.addConversationToFunnel(42, { funnelId: 3, stageId: 4 });

    expect(axiosMock.get).toHaveBeenCalledWith(
      `${base}/conversations/42/crm_tasks`
    );
    expect(axiosMock.post).toHaveBeenCalledWith(
      `${base}/conversations/42/crm_tasks`,
      { funnel_id: 3, stage_id: 4 }
    );
  });
});
