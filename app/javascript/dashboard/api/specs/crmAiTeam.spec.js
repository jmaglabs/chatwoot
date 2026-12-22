import {
  AiTeamActivitiesAPI,
  AiTeamAgentsAPI,
  AiTeamSchedulesAPI,
  AiTeamThreadsAPI,
} from '../crmAiTeam';

describe('Equipe de IA API', () => {
  const originalAxios = window.axios;
  const originalPathname = window.location.pathname;
  const axiosMock = {
    get: vi.fn(() => Promise.resolve()),
    patch: vi.fn(() => Promise.resolve()),
    post: vi.fn(() => Promise.resolve()),
    delete: vi.fn(() => Promise.resolve()),
  };

  beforeEach(() => {
    vi.clearAllMocks();
    window.history.pushState({}, '', '/app/accounts/7/ai-team');
    window.axios = axiosMock;
  });

  afterEach(() => {
    window.axios = originalAxios;
    window.history.pushState({}, '', originalPathname);
  });

  it('asks on a chat of the Central', () => {
    AiTeamThreadsAPI.ask(3, { content: 'Leads de ontem' });
    expect(axiosMock.post).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_team_threads/3/ask',
      { content: 'Leads de ontem' }
    );
  });

  it('changes an agent by its kind and a schedule by its id', () => {
    AiTeamAgentsAPI.update('analyst', { enabled: false });
    expect(axiosMock.patch).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_team_agents/analyst',
      { enabled: false }
    );
    AiTeamSchedulesAPI.delete(5);
    expect(axiosMock.delete).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_team_schedules/5'
    );
  });

  it('lists the activity log with its filters', () => {
    AiTeamActivitiesAPI.list({ page: 2, status: 'blocked' });
    expect(axiosMock.get).toHaveBeenCalledWith(
      '/api/v1/accounts/7/crm/ai_team_activities',
      { params: { page: 2, status: 'blocked' } }
    );
  });
});
