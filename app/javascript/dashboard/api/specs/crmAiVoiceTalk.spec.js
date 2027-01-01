import CrmAiVoiceTalkAPI from '../crmAiVoiceTalk';

describe('CrmAiVoiceTalkAPI', () => {
  const originalAxios = window.axios;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    vi.clearAllMocks();
  });

  it('asks what is needed before talking', () => {
    CrmAiVoiceTalkAPI.getStatus();

    expect(axiosMock.get).toHaveBeenCalledWith('/api/v1/crm/ai_voice_talk');
  });

  it('sends the recording and asks for a paid voice', () => {
    CrmAiVoiceTalkAPI.transcribe(new Blob(['fala']));
    CrmAiVoiceTalkAPI.speak(2, 7);

    const [path, data] = axiosMock.post.mock.calls[0];
    expect(path).toBe('/api/v1/crm/ai_voice_talk/transcribe');
    expect(data.get('audio').size).toBe(4);
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/crm/ai_voice_talk/speak',
      { message_id: 2, agent_id: 7 }
    );
  });
});
