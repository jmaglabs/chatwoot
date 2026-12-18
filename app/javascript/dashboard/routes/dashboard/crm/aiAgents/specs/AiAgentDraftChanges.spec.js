import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import AiAgentDraftChanges from '../components/AiAgentDraftChanges.vue';

const mocks = vi.hoisted(() => ({ open: vi.fn() }));

vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  return { useMapGetter: () => ref([]) };
});
vi.mock('dashboard/api/crmAiAgents', () => ({ default: { get: vi.fn() } }));

const DialogStub = {
  methods: { open: mocks.open },
  template: '<div role="dialog"><slot /></div>',
};

const config = (overrides = {}) => ({
  name: 'Luna',
  role: 'specialist',
  instructions: 'Seja breve.\nFale de vendas.',
  route_agent_ids: [],
  ...overrides,
});

const mountChanges = draft =>
  mount(AiAgentDraftChanges, {
    props: { published: config(), draft },
    global: { stubs: { Dialog: DialogStub } },
  });

const find = (wrapper, id) => wrapper.find(`[data-testid="${id}"]`);

describe('Changes of a draft', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmAiAgentsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 4, name: 'Sol' }] },
    });
  });

  it('shows only the fields that change, with the lines marked', async () => {
    const wrapper = mountChanges(
      config({ instructions: 'Seja breve.\nFale de suporte.' })
    );

    await find(wrapper, 'ai-agent-compare').trigger('click');
    await flushPromises();

    expect(mocks.open).toHaveBeenCalled();
    expect(wrapper.findAll('[data-testid="ai-agent-change"]')).toHaveLength(1);
    expect(wrapper.findAll('del').map(line => line.text())).toEqual([
      'Fale de vendas.',
    ]);
    expect(wrapper.findAll('ins').map(line => line.text())).toEqual([
      'Fale de suporte.',
    ]);
  });

  it('names the agents it would pass to', async () => {
    const wrapper = mountChanges(config({ route_agent_ids: [4] }));

    await find(wrapper, 'ai-agent-compare').trigger('click');
    await flushPromises();

    expect(find(wrapper, 'ai-agent-change-draft').text()).toContain('Sol');
  });

  it('says when the draft is the same', () => {
    const wrapper = mountChanges(config());

    expect(find(wrapper, 'ai-agent-changed-fields').text()).toBe(
      'CRM_AI_AGENTS.CHANGES.NONE'
    );
    expect(find(wrapper, 'ai-agent-compare').exists()).toBe(false);
  });
});
