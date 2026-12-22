import { flushPromises, mount } from '@vue/test-utils';
import { withFullI18n } from 'test-i18n';
import { AiTeamAgentsAPI } from 'dashboard/api/crmAiTeam';
import AiTeamSettingsPage from '../pages/AiTeamSettingsPage.vue';

withFullI18n('pt_BR');

vi.mock('dashboard/composables', () => ({ useAlert: vi.fn() }));
vi.mock('dashboard/api/crmAiTeam', () => ({
  AiTeamAgentsAPI: { get: vi.fn(), update: vi.fn() },
}));
vi.mock('../../components/CrmPageLayout.vue', () => ({
  default: {
    props: ['title', 'description'],
    template: '<main><h1>{{ title }}</h1><slot /></main>',
  },
}));
vi.mock('../components/AiTeamTabs.vue', () => ({
  default: { template: '<nav />' },
}));

const agent = (kind, extra = {}) => ({
  kind,
  enabled: true,
  autonomy: 'suggest',
  daily_limit: null,
  monthly_limit: null,
  business_hours_only: true,
  available: false,
  acts: true,
  permission: 'contact_edit',
  allowed: true,
  ...extra,
});

describe('AiTeamSettingsPage', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    AiTeamAgentsAPI.get.mockResolvedValue({
      data: {
        ai_ready: true,
        payload: [
          agent('prospector'),
          agent('analyst', {
            available: true,
            acts: false,
            permission: 'report_manage',
          }),
          agent('supervisor', {
            available: true,
            acts: false,
            suggests: true,
            permission: 'attendance_view',
          }),
        ],
      },
    });
  });

  it('lists the agents in order, the next ones as coming soon', async () => {
    const wrapper = mount(AiTeamSettingsPage);
    await flushPromises();
    const cards = wrapper.findAll('[data-testid^="ai-team-agent-"]');
    expect(cards.map(card => card.attributes('data-testid'))).toEqual([
      'ai-team-agent-analyst',
      'ai-team-agent-prospector',
      'ai-team-agent-supervisor',
    ]);
    expect(cards[0].text()).toContain('Só leitura');
    expect(cards[0].text()).toContain('funções com Relatórios');
    expect(cards[1].text()).toContain('Em breve');
    expect(cards[1].find('[role="switch"]').exists()).toBe(false);
    // Suggest-only: no autonomy to choose, a person makes the changes.
    expect(cards[2].text()).toContain('Só sugere');
    expect(cards[2].text()).not.toContain('Só leitura');
    expect(cards[2].find('fieldset').exists()).toBe(false);
  });

  it('switches an agent off at once', async () => {
    AiTeamAgentsAPI.update.mockResolvedValue({
      data: agent('analyst', { available: true, acts: false, enabled: false }),
    });
    const wrapper = mount(AiTeamSettingsPage);
    await flushPromises();
    await wrapper
      .find('[data-testid="ai-team-agent-analyst"] [role="switch"]')
      .trigger('click');
    await flushPromises();
    expect(AiTeamAgentsAPI.update).toHaveBeenCalledWith('analyst', {
      enabled: false,
    });
  });
});
