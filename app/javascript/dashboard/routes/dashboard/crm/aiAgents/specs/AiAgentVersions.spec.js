import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import AiAgentVersions from '../components/AiAgentVersions.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn(), open: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  const getters = {
    'teams/getTeams': [{ id: 5, name: 'Suporte' }],
    'agents/getAgents': [],
  };
  return { useMapGetter: name => ref(getters[name]) };
});
vi.mock('dashboard/api/crmAiAgents', () => ({
  default: {
    get: vi.fn(),
    getVersions: vi.fn(),
    getVersion: vi.fn(),
    restoreVersion: vi.fn(),
  },
}));

const DialogStub = {
  methods: { open: mocks.open },
  template: '<div role="dialog"><slot /></div>',
};

const version = (overrides = {}) => ({
  id: 12,
  number: 2,
  source: 'published',
  user_name: 'Ana',
  created_at: '2026-12-18T12:00:00Z',
  current: true,
  changed_fields: ['instructions'],
  ...overrides,
});

const mountVersions = async (props = {}) => {
  const wrapper = mount(AiAgentVersions, {
    props: { agentId: 3, ...props },
    global: { stubs: { Spinner: true, Dialog: DialogStub } },
  });
  await flushPromises();
  return wrapper;
};

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('AI agent versions', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 4, name: 'Sol' }] },
    });
    CrmAiAgentsAPI.getVersions.mockResolvedValue({
      data: {
        payload: [
          version(),
          version({
            id: 11,
            number: 1,
            source: 'created',
            current: false,
            changed_fields: [],
          }),
        ],
      },
    });
  });

  it('lists who published what, with the one in use', async () => {
    const wrapper = await mountVersions();
    const rows = wrapper.findAll('[data-testid="ai-agent-version-row"]');

    expect(rows).toHaveLength(2);
    expect(rows[0].text()).toContain('Ana');
    expect(
      rows[0].find('[data-testid="ai-agent-version-current"]').exists()
    ).toBe(true);
    expect(
      rows[0].find('[data-testid="ai-agent-version-changes"]').exists()
    ).toBe(true);
    // The version in use has nothing to restore.
    expect(
      wrapper.findAll('[data-testid="ai-agent-version-restore"]')
    ).toHaveLength(1);
  });

  it('says when an external AI published a version', async () => {
    CrmAiAgentsAPI.getVersions.mockResolvedValue({
      data: {
        payload: [version({ user_name: null, mcp_access_name: 'Claude' })],
      },
    });
    const wrapper = await mountVersions();

    expect(find(wrapper, 'ai-agent-version-row').text()).toContain(
      'CRM_AI_AGENTS.MCP.AUTHOR'
    );
  });

  it('restores an old version only after a confirmation, saying what was left blank', async () => {
    CrmAiAgentsAPI.restoreVersion.mockResolvedValue({
      data: { number: 3, missing_fields: ['handoff_team_id'] },
    });
    const wrapper = await mountVersions({ hasChanges: true });

    await find(wrapper, 'ai-agent-version-restore').trigger('click');
    expect(CrmAiAgentsAPI.restoreVersion).not.toHaveBeenCalled();
    expect(find(wrapper, 'ai-agent-version-unsaved').exists()).toBe(true);

    await find(wrapper, 'ai-agent-version-confirm').trigger('click');
    await flushPromises();
    expect(CrmAiAgentsAPI.restoreVersion).toHaveBeenCalledWith(3, 11);
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_AI_AGENTS.VERSIONS.RESTORED_PARTLY'
    );
    expect(wrapper.emitted('restored')).toHaveLength(1);
  });

  it('keeps the version in use when the restore is refused', async () => {
    CrmAiAgentsAPI.restoreVersion.mockRejectedValue({
      response: { data: { message: 'O nome já está em uso.' } },
    });
    const wrapper = await mountVersions();

    await find(wrapper, 'ai-agent-version-restore').trigger('click');
    await find(wrapper, 'ai-agent-version-confirm').trigger('click');
    await flushPromises();
    expect(find(wrapper, 'ai-agent-versions-error').text()).toBe(
      'O nome já está em uso.'
    );
    expect(wrapper.emitted('restored')).toBeUndefined();
  });

  it('opens a version with names instead of ids, even of what is gone', async () => {
    CrmAiAgentsAPI.getVersion.mockResolvedValue({
      data: {
        payload: version({
          config: {
            name: 'Luna',
            role: 'triage',
            instructions: 'Seja breve.',
            route_agent_ids: [4, 99],
            capabilities: ['handoff'],
            handoff_team_id: 5,
            max_replies_per_conversation: 20,
          },
        }),
      },
    });
    const wrapper = await mountVersions();
    await find(wrapper, 'ai-agent-version-view').trigger('click');
    await flushPromises();

    expect(CrmAiAgentsAPI.getVersion).toHaveBeenCalledWith(3, 12);
    expect(mocks.open).toHaveBeenCalled();
    const text = find(wrapper, 'ai-agent-version-config').text();
    expect(text).toContain('Seja breve.');
    expect(text).toContain('Sol, CRM_AI_AGENTS.VERSIONS.GONE');
    expect(text).toContain('Suporte');
    expect(text).toContain('CRM_AI_AGENTS.VERSIONS.BLANK');
  });

  it('says the history is empty, or offers a retry', async () => {
    CrmAiAgentsAPI.getVersions.mockResolvedValueOnce({ data: { payload: [] } });
    const empty = await mountVersions();
    expect(find(empty, 'ai-agent-versions-empty').exists()).toBe(true);

    CrmAiAgentsAPI.getVersions.mockRejectedValueOnce(new Error('offline'));
    const failed = await mountVersions();
    expect(failed.get('[role="alert"]').text()).toBe(
      'CRM_AI_AGENTS.VERSIONS.LOAD_ERROR'
    );
  });
});
