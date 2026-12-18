import CrmAiAgentsAPI from '../crmAiAgents';

describe('#CrmAiAgentsAPI', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const base = '/api/v1/accounts/7/crm/ai_agents/3';
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    put: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    vi.clearAllMocks();
    window.history.pushState({}, '', '/app/accounts/7/ai-agents');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('saves, publishes and discards a draft', () => {
    const config = { name: 'Luna' };
    CrmAiAgentsAPI.saveDraft(3, config);
    CrmAiAgentsAPI.publish(3, config);
    CrmAiAgentsAPI.discardDraft(3);
    expect(axiosMock.put).toHaveBeenCalledWith(`${base}/draft`, config);
    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/publish`, config);
    expect(axiosMock.delete).toHaveBeenCalledWith(`${base}/draft`);
  });

  it('tests an agent', () => {
    const data = { messages: [{ role: 'user', content: 'Oi' }] };
    CrmAiAgentsAPI.test(3, data);
    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/test`, data);
  });

  it('lists, opens and restores versions', () => {
    CrmAiAgentsAPI.getVersions(3);
    CrmAiAgentsAPI.getVersion(3, 12);
    CrmAiAgentsAPI.restoreVersion(3, 12);
    expect(axiosMock.get).toHaveBeenCalledWith(`${base}/versions`);
    expect(axiosMock.get).toHaveBeenCalledWith(`${base}/versions/12`);
    expect(axiosMock.post).toHaveBeenCalledWith(`${base}/versions/12/restore`);
  });
});
