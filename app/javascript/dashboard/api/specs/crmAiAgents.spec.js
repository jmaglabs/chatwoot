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

  it('sends a customer file to the test with what the agent reads', () => {
    const file = new File(['x'], 'audio.ogg', { type: 'audio/ogg' });
    CrmAiAgentsAPI.testMedia(3, {
      file,
      config: {
        provider: 'openai',
        model: null,
        hear_audio: true,
        see_images: false,
        read_pdfs: true,
        see_videos: true,
        route_agent_ids: [4, 5],
        instructions: 'Seja breve.',
      },
      answeringId: 4,
    });

    const [url, data] = axiosMock.post.mock.lastCall;
    expect(url).toBe(`${base}/test_media`);
    expect(data.get('file')).toBe(file);
    expect(data.get('answering_id')).toBe('4');
    expect(data.get('config[provider]')).toBe('openai');
    expect(data.get('config[model]')).toBe('');
    expect(data.get('config[hear_audio]')).toBe('true');
    expect(data.get('config[see_images]')).toBe('false');
    expect(data.get('config[read_pdfs]')).toBe('true');
    expect(data.get('config[see_videos]')).toBe('true');
    expect(data.getAll('config[route_agent_ids][]')).toEqual(['4', '5']);
    expect(data.has('config[instructions]')).toBe(false);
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
