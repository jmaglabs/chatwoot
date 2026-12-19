import { flushPromises, mount } from '@vue/test-utils';
import CrmAiAgentsAPI from 'dashboard/api/crmAiAgents';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import AiAgentDraftChanges from '../components/AiAgentDraftChanges.vue';

const mocks = vi.hoisted(() => ({ open: vi.fn() }));

vi.mock('dashboard/composables/store', async () => {
  const { ref } = await import('vue');
  return { useMapGetter: () => ref([]) };
});
vi.mock('dashboard/api/crmAiAgents', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmKnowledgeItems', () => ({
  default: { get: vi.fn() },
}));
vi.mock('dashboard/api/crmAiTools', () => ({
  default: { get: vi.fn().mockResolvedValue({ data: { payload: [] } }) },
}));
vi.mock('dashboard/api/crmFunnels', () => ({ default: { get: vi.fn() } }));
vi.mock('dashboard/api/crmKnowledgeFiles', () => ({
  default: { get: vi.fn() },
}));

const DialogStub = {
  methods: { open: mocks.open },
  template: '<div role="dialog"><slot /></div>',
};

const config = (overrides = {}) => ({
  name: 'Luna',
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

  it('names the articles and the files it would read', async () => {
    CrmKnowledgeItemsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 7, title: 'Trocas' }] },
    });
    CrmKnowledgeFilesAPI.get.mockRejectedValue(new Error('offline'));
    const wrapper = mountChanges(
      config({
        knowledge_scope: 'selected',
        knowledge_item_ids: [7],
        knowledge_file_ids: [9],
      })
    );

    await find(wrapper, 'ai-agent-compare').trigger('click');
    await flushPromises();

    const drafts = wrapper.findAll('[data-testid="ai-agent-change-draft"]');
    expect(drafts).toHaveLength(3);
    expect(drafts[1].text()).toContain('Trocas');
    expect(drafts[2].text()).toContain('#9');
  });

  it('writes the hours and the entry filters', async () => {
    CrmFunnelsAPI.get.mockResolvedValue({
      data: { payload: [{ id: 7, name: 'Vendas' }] },
    });
    const wrapper = mountChanges(
      config({
        schedule: [
          null,
          { start: '08:00', end: '18:00' },
          null,
          null,
          null,
          null,
          { start: '22:00', end: '02:00' },
        ],
        closed_on_holidays: true,
        filters: { keywords: ['boleto', 'pix'], include_funnel_ids: [7] },
      })
    );

    await find(wrapper, 'ai-agent-compare').trigger('click');
    await flushPromises();

    const drafts = wrapper
      .findAll('[data-testid="ai-agent-change-draft"]')
      .map(item => item.text());
    expect(drafts).toHaveLength(3);
    expect(drafts[0]).toContain('CRM_AI_AGENTS.SCHEDULE.DAYS.1: 08:00 - 18:00');
    expect(drafts[0]).toContain(
      'CRM_AI_AGENTS.SCHEDULE.DAYS.6: 22:00 - 02:00 (CRM_AI_AGENTS.SCHEDULE.NEXT_DAY)'
    );
    expect(drafts[0]).not.toContain('DAYS.0');
    expect(drafts[2]).toContain('CRM_AI_AGENTS.FILTERS.KEYWORDS: boleto, pix');
    expect(drafts[2]).toContain(
      'CRM_AI_AGENTS.FILTERS.INCLUDE_FUNNEL_IDS: Vendas'
    );
  });

  it('says when the draft is the same', () => {
    const wrapper = mountChanges(config());

    expect(find(wrapper, 'ai-agent-changed-fields').text()).toBe(
      'CRM_AI_AGENTS.CHANGES.NONE'
    );
    expect(find(wrapper, 'ai-agent-compare').exists()).toBe(false);
  });
});
