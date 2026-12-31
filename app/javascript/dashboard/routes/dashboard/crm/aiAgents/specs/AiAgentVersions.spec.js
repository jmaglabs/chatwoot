import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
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

vi.mock('dashboard/api/crmKnowledgeItems', () => ({
  default: { get: vi.fn() },
}));
vi.mock('dashboard/api/crmAiTools', () => ({
  default: { get: vi.fn().mockResolvedValue({ data: { payload: [] } }) },
}));
vi.mock('dashboard/api/crmFunnels', () => ({
  default: { get: vi.fn().mockResolvedValue({ data: { payload: [] } }) },
}));
vi.mock('dashboard/api/crmKnowledgeFiles', () => ({
  default: { get: vi.fn() },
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
    CrmKnowledgeItemsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 21, title: 'Horários' }] },
    });
    CrmKnowledgeFilesAPI.get.mockResolvedValue({
      data: { payload: [{ id: 31, name: 'Tabela.pdf' }] },
    });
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

  it('warns when the restored version chose articles that are off now', async () => {
    CrmAiAgentsAPI.restoreVersion.mockResolvedValue({
      data: {
        number: 3,
        missing_fields: [],
        off_knowledge: [{ kind: 'article', id: 7, name: 'Entrega' }],
      },
    });
    const wrapper = await mountVersions();

    await find(wrapper, 'ai-agent-version-restore').trigger('click');
    await find(wrapper, 'ai-agent-version-confirm').trigger('click');
    await flushPromises();
    expect(mocks.alert).toHaveBeenCalledWith(
      'CRM_AI_AGENTS.VERSIONS.RESTORED CRM_AI_AGENTS.VERSIONS.RESTORED_OFF'
    );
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
            // Old versions still have it; it means nothing now.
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
    // Old versions still have the limit, which does not exist any more.
    expect(text).not.toContain('REPLY_LIMIT');
    expect(text).not.toContain('max_replies_per_conversation');
  });

  const openVersion = async config => {
    CrmAiAgentsAPI.getVersion.mockResolvedValue({
      data: { payload: version({ config }) },
    });
    const wrapper = await mountVersions();
    await find(wrapper, 'ai-agent-version-view').trigger('click');
    await flushPromises();
    return find(wrapper, 'ai-agent-version-config').text();
  };

  it('says in words which customer files a version reads', async () => {
    const text = await openVersion({
      hear_audio: true,
      see_images: false,
      read_pdfs: true,
      see_videos: true,
    });
    expect(text).toContain('CRM_AI_AGENTS.MEDIA.READ_PDFS');
    expect(text).toContain('CRM_AI_AGENTS.MEDIA.SEE_VIDEOS');
    expect(text).toContain('CRM_AI_AGENTS.MEDIA.YES');
    expect(text).toContain('CRM_AI_AGENTS.MEDIA.NO');
  });

  it('names what a version chose from the knowledge base, even what is gone', async () => {
    const chosen = {
      knowledge_scope: 'selected',
      knowledge_item_ids: [21, 22],
      knowledge_file_ids: [31],
    };
    const text = await openVersion(chosen);
    expect(text).toContain('CRM_AI_AGENTS.KNOWLEDGE.SELECTED');
    expect(text).toContain('Horários, CRM_AI_AGENTS.VERSIONS.GONE');
    expect(text).toContain('Tabela.pdf');
    expect(text).not.toContain('CRM_AI_AGENTS.VERSIONS.OLD_KNOWLEDGE');

    // Without the list nothing is said to be gone.
    CrmKnowledgeFilesAPI.get.mockRejectedValueOnce(new Error('offline'));
    const offline = await openVersion(chosen);
    expect(offline).toContain('#31');
    expect(offline).toContain('Horários');
  });

  it('still shows the old text of a version from before the choice', async () => {
    const text = await openVersion({ knowledge: 'Abrimos às 9h.' });
    expect(text).toContain('CRM_AI_AGENTS.KNOWLEDGE.ALL');
    expect(text).toContain('CRM_AI_AGENTS.VERSIONS.OLD_KNOWLEDGE');
    expect(text).toContain('Abrimos às 9h.');
    expect(text).not.toContain('CRM_AI_AGENTS.VERSIONS.ARTICLES');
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
