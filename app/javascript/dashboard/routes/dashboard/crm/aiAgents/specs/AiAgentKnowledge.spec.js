import { flushPromises, mount } from '@vue/test-utils';
import { ref } from 'vue';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import AiAgentKnowledge from '../components/AiAgentKnowledge.vue';

vi.mock('vue-router', () => ({
  useRouter: () => ({ resolve: ({ name }) => ({ href: `/${name}` }) }),
}));
vi.mock('dashboard/composables/useAccount', () => ({
  useAccount: () => ({ accountScopedRoute: name => ({ name }) }),
}));
vi.mock('dashboard/api/crmKnowledgeItems', () => ({
  default: { get: vi.fn() },
}));
vi.mock('dashboard/api/crmKnowledgeFiles', () => ({
  default: { get: vi.fn() },
}));

const article = (id, title, extra = {}) => ({
  id,
  title,
  active: true,
  crm_ai_agent_id: null,
  ...extra,
});
const file = (id, name, extra = {}) => ({
  id,
  name,
  kind: 'pdf',
  status: 'ready',
  active: true,
  ...extra,
});
const withBase = (articles, files) => {
  CrmKnowledgeItemsAPI.get.mockResolvedValue({ data: { payload: articles } });
  CrmKnowledgeFilesAPI.get.mockResolvedValue({ data: { payload: files } });
};

const form = ref({});
let wrapper;
const mountChoice = async (choice = {}) => {
  form.value = {
    knowledge_scope: 'selected',
    knowledge_item_ids: [],
    knowledge_file_ids: [],
    ...choice,
  };
  wrapper = mount(
    {
      components: { AiAgentKnowledge },
      setup: () => ({ form }),
      template: '<AiAgentKnowledge v-model="form" agent-id="3" />',
    },
    { global: { stubs: { Spinner: true } } }
  );
  await flushPromises();
};
const find = id => wrapper.find(`[data-testid="ai-agent-knowledge-${id}"]`);
const entries = () =>
  wrapper.findAll('[data-testid="ai-agent-knowledge-entry"]');
const comeBack = async () => {
  window.dispatchEvent(new Event('focus'));
  await flushPromises();
};

describe('AI agent knowledge choice', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    withBase(
      [
        article(1, 'Horários'),
        article(2, 'Só da Luna', { crm_ai_agent_id: 3 }),
        article(9, 'Só do Sol', { crm_ai_agent_id: 4 }),
      ],
      [
        file(1, 'Preços.pdf'),
        file(2, 'Foto.pdf', { status: 'failed' }),
        file(3, 'Antigo.xlsx', { kind: 'xlsx', active: false }),
      ]
    );
  });
  afterEach(() => wrapper.unmount());

  it('reads the whole base with no list to tick', async () => {
    await mountChoice({ knowledge_scope: 'all' });
    expect(entries()).toHaveLength(0);
    expect(find('warning').exists()).toBe(false);
    expect(find('open').attributes()).toMatchObject({
      href: '/crm_ai_knowledge',
      target: '_blank',
    });
  });

  it('lists articles and files with type and status, the ticked ones first', async () => {
    await mountChoice({ knowledge_file_ids: [3] });

    const texts = entries().map(entry => entry.text());
    expect(texts).toHaveLength(5);
    expect(texts[0]).toContain('Antigo.xlsx');
    expect(texts[0]).toContain('XLSX');
    expect(texts[0]).toContain('CRM_KNOWLEDGE.OFF');
    expect(texts.join()).not.toContain('Só do Sol');
    expect(texts.find(text => text.includes('Só da Luna'))).toContain(
      'CRM_AI_AGENTS.KNOWLEDGE.OWN'
    );
    expect(texts.find(text => text.includes('Foto.pdf'))).toContain(
      'CRM_KNOWLEDGE.FILES.FAILED'
    );
    // What was chosen is off, so the agent knows nothing yet.
    expect(find('warning').text()).toBe(
      'CRM_AI_AGENTS.KNOWLEDGE.NONE_READY_CHOSEN'
    );
  });

  it('searches without accents and tells an article from a file with the same id', async () => {
    await mountChoice();
    await find('search').setValue('precos');
    expect(entries()).toHaveLength(1);
    await entries()[0].get('input').setValue(true);
    expect(form.value.knowledge_file_ids).toEqual([1]);
    expect(form.value.knowledge_item_ids).toEqual([]);

    await find('search').setValue('nada disso');
    expect(find('no-results').exists()).toBe(true);
  });

  it('says the base is empty', async () => {
    withBase([], []);
    await mountChoice({ knowledge_scope: 'all' });
    expect(find('warning').text()).toBe('CRM_AI_AGENTS.KNOWLEDGE.EMPTY');
  });

  it('shows what was added in the other tab and drops what was deleted there', async () => {
    await mountChoice({ knowledge_item_ids: [1], knowledge_file_ids: [1] });
    expect(find('removed').exists()).toBe(false);

    withBase([article(5, 'Entrega')], [file(1, 'Preços.pdf')]);
    await comeBack();
    expect(wrapper.text()).toContain('Entrega');
    expect(form.value.knowledge_item_ids).toEqual([]);
    expect(form.value.knowledge_file_ids).toEqual([1]);
    expect(find('removed').exists()).toBe(true);
  });

  it('keeps the choice when the list does not load', async () => {
    CrmKnowledgeFilesAPI.get.mockRejectedValueOnce(new Error('offline'));
    await mountChoice({ knowledge_item_ids: [1] });
    expect(find('error').exists()).toBe(true);
    expect(form.value.knowledge_item_ids).toEqual([1]);

    await find('error').get('button').trigger('click');
    await flushPromises();
    expect(entries()).toHaveLength(5);

    CrmKnowledgeFilesAPI.get.mockRejectedValueOnce(new Error('offline'));
    await comeBack();
    expect(entries()).toHaveLength(5);
    expect(find('error').exists()).toBe(false);
  });
});
