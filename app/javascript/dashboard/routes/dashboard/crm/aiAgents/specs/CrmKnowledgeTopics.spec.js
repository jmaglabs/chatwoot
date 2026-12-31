import { flushPromises, mount } from '@vue/test-utils';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeBase from '../components/CrmKnowledgeBase.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/api/crmKnowledgeItems', () => ({
  default: { get: vi.fn(), organize: vi.fn() },
}));
vi.mock('dashboard/api/crmKnowledgeFiles', () => ({
  default: {
    get: vi.fn(),
    show: vi.fn(),
    upload: vi.fn(),
    topics: vi.fn(),
    discardTopics: vi.fn(),
    confirmTopics: vi.fn(),
  },
}));
vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description', 'disableConfirmButton'],
    emits: ['confirm'],
    data: () => ({ isOpen: false }),
    methods: {
      open() {
        this.isOpen = true;
      },
      close() {
        this.isOpen = false;
      },
    },
    template: `<div v-if="isOpen" data-testid="dialog">
      <p data-testid="dialog-description">{{ description }}</p>
      <slot name="description" /><slot />
      <button type="button" data-testid="dialog-confirm" :disabled="disableConfirmButton" @click="$emit('confirm')" />
    </div>`,
  },
}));

const file = (overrides = {}) => ({
  id: 1,
  name: 'trocas.pdf',
  kind: 'pdf',
  byte_size: 1536,
  status: 'review',
  failure: null,
  active: true,
  pages: 3,
  image_pages: 0,
  topics: { status: 'ready', count: 2, done: 10, total: 10, failure: null },
  ...overrides,
});
const topics = [
  { title: 'Prazo', subject: 'policies', content: 'Trocas em 30 dias' },
  { title: 'Frete', subject: null, content: 'Frete por conta da loja' },
];
const shown = (overrides = {}) => ({
  data: {
    payload: {
      ...file(),
      text: 'x',
      topics_token: 'abc',
      topics_list: topics,
      estimate: { calls: 2, cost_cents: 3 },
      ...overrides,
    },
  },
});
const article = {
  id: 7,
  title: 'Entrega',
  content: '5 dias.',
  active: true,
  file_name: 'entrega.docx',
};
const listItems = (meta = {}) =>
  CrmKnowledgeItemsAPI.get.mockResolvedValue({
    data: { payload: [article], meta },
  });
const listFiles = list =>
  CrmKnowledgeFilesAPI.get.mockResolvedValue({ data: { payload: list } });

let mounted;
const mountBase = async () => {
  const wrapper = mount(CrmKnowledgeBase, {
    global: { stubs: { Spinner: true } },
  });
  mounted = wrapper;
  await flushPromises();
  return wrapper;
};

const get = (wrapper, id) => wrapper.get(`[data-testid="${id}"]`);
const all = (wrapper, id) => wrapper.findAll(`[data-testid="${id}"]`);
const press = async (wrapper, id) => {
  await get(wrapper, id).trigger('click');
  await flushPromises();
};
const confirmButton = wrapper => get(wrapper, 'dialog-confirm');

describe('files that become topics', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    vi.useFakeTimers();
    listItems({ max_items: 300 });
    listFiles([file()]);
    CrmKnowledgeFilesAPI.show.mockResolvedValue(shown());
    CrmKnowledgeFilesAPI.confirmTopics.mockResolvedValue({
      data: { payload: { created: 1 } },
    });
  });

  afterEach(() => {
    mounted.unmount();
    vi.useRealTimers();
  });

  it('confirms only what was kept, after the person says they know the file goes', async () => {
    const wrapper = await mountBase();
    expect(get(wrapper, 'knowledge-file-topics').text()).toContain(
      'CRM_KNOWLEDGE.TOPICS.READY'
    );
    expect(all(wrapper, 'knowledge-file-active')).toHaveLength(0);

    await press(wrapper, 'knowledge-file-review');
    expect(all(wrapper, 'knowledge-topic')).toHaveLength(2);
    expect(all(wrapper, 'knowledge-topics-image-pages')).toHaveLength(0);
    expect(confirmButton(wrapper).element.disabled).toBe(true);

    await all(wrapper, 'knowledge-topic-edit')[0].trigger('click');
    await get(wrapper, 'knowledge-topic-title').get('input').setValue('Trocas');
    await all(wrapper, 'knowledge-topic-remove')[1].trigger('click');
    await get(wrapper, 'knowledge-topics-aware').setValue(true);
    listFiles([]);
    await press(wrapper, 'dialog-confirm');

    expect(CrmKnowledgeFilesAPI.confirmTopics).toHaveBeenCalledWith(1, {
      token: 'abc',
      topics: [
        { title: 'Trocas', content: 'Trocas em 30 dias', subject: 'policies' },
      ],
    });
    expect(mocks.alert).toHaveBeenCalledWith('CRM_KNOWLEDGE.TOPICS.CREATED');
    expect(all(wrapper, 'knowledge-file-row')).toHaveLength(0);
  });

  it('keeps what was changed when the dialog is opened again', async () => {
    const wrapper = await mountBase();
    await press(wrapper, 'knowledge-file-review');
    await all(wrapper, 'knowledge-topic-remove')[0].trigger('click');

    await press(wrapper, 'knowledge-file-review');

    expect(all(wrapper, 'knowledge-topic-edit')).toHaveLength(1);
    expect(get(wrapper, 'knowledge-topics-aware').element.checked).toBe(false);
  });

  it('does not let confirm what does not fit', async () => {
    listItems({ max_items: 2 });
    const wrapper = await mountBase();

    await press(wrapper, 'knowledge-file-review');
    await get(wrapper, 'knowledge-topics-aware').setValue(true);

    expect(get(wrapper, 'knowledge-topics-dialog').text()).toContain(
      'CRM_KNOWLEDGE.TOPICS.OVER_ROOM'
    );
    expect(confirmButton(wrapper).element.disabled).toBe(true);
  });

  it('shows the new topics when they changed meanwhile', async () => {
    CrmKnowledgeFilesAPI.confirmTopics.mockRejectedValue({
      response: { status: 409, data: { message: 'changed' } },
    });
    const wrapper = await mountBase();
    await press(wrapper, 'knowledge-file-review');
    await get(wrapper, 'knowledge-topics-aware').setValue(true);
    CrmKnowledgeFilesAPI.show.mockResolvedValue(
      shown({ topics_token: 'def', topics_list: [topics[0]] })
    );

    await press(wrapper, 'dialog-confirm');

    expect(get(wrapper, 'knowledge-topics-error').text()).toBe('changed');
    expect(all(wrapper, 'knowledge-topic')).toHaveLength(1);
    expect(confirmButton(wrapper).element.disabled).toBe(true);
  });

  it('asks before spending the AI on a file kept from before', async () => {
    listFiles([file({ status: 'ready', topics: null })]);
    CrmKnowledgeFilesAPI.topics.mockResolvedValue({
      data: {
        payload: file({
          status: 'ready',
          topics: { status: 'working', done: 0, total: 0, count: 0 },
        }),
      },
    });
    const wrapper = await mountBase();

    await press(wrapper, 'knowledge-file-convert');
    expect(CrmKnowledgeFilesAPI.topics).not.toHaveBeenCalled();
    expect(get(wrapper, 'dialog-description').text()).toContain(
      'CRM_KNOWLEDGE.TOPICS.COST'
    );
    await press(wrapper, 'dialog-confirm');

    expect(CrmKnowledgeFilesAPI.topics).toHaveBeenCalledWith(1);
    expect(get(wrapper, 'knowledge-file-topics').text()).toContain(
      'CRM_KNOWLEDGE.TOPICS.WORKING'
    );
    expect(all(wrapper, 'knowledge-file-convert')).toHaveLength(0);

    listFiles([file({ status: 'ready' })]);
    await vi.advanceTimersByTimeAsync(5000);
    expect(all(wrapper, 'knowledge-file-review')).toHaveLength(1);
  });

  it('warns of pages it did not read, before the original is erased', async () => {
    listFiles([file({ image_pages: 2 })]);
    const wrapper = await mountBase();
    expect(get(wrapper, 'knowledge-file-note').text()).toBe(
      'CRM_KNOWLEDGE.FILES.IMAGE_PAGES'
    );

    await press(wrapper, 'knowledge-file-review');
    expect(get(wrapper, 'knowledge-topics-image-pages').text()).toBe(
      'CRM_KNOWLEDGE.FILES.IMAGE_PAGES'
    );
    expect(get(wrapper, 'knowledge-topics-warning').text()).toContain(
      'CRM_KNOWLEDGE.TOPICS.NOT_READ'
    );
  });

  it('asks before losing topics that are ready', async () => {
    CrmKnowledgeFilesAPI.discardTopics.mockResolvedValue({
      data: { payload: file({ topics: null }) },
    });
    const wrapper = await mountBase();

    await press(wrapper, 'knowledge-file-discard');
    expect(CrmKnowledgeFilesAPI.discardTopics).not.toHaveBeenCalled();
    await press(wrapper, 'dialog-confirm');

    expect(CrmKnowledgeFilesAPI.discardTopics).toHaveBeenCalledWith(1);
    expect(all(wrapper, 'knowledge-file-organize')).toHaveLength(1);
  });

  it('takes no new file without an AI, and says how to turn it on', async () => {
    listItems({ ai_blocked: 'provider_missing' });
    listFiles([
      file({ status: 'ready', topics: null }),
      file({ id: 2, topics: null }),
    ]);
    const wrapper = await mountBase();

    expect(get(wrapper, 'knowledge-ai-blocked').text()).toBe(
      'CRM_KNOWLEDGE.AI_BLOCKED.PROVIDER_MISSING'
    );
    [
      'knowledge-upload',
      'knowledge-file-convert',
      'knowledge-file-organize',
    ].forEach(id => expect(get(wrapper, id).element.disabled).toBe(true));
    await get(wrapper, 'knowledge-file-input').trigger('change');
    expect(CrmKnowledgeFilesAPI.upload).not.toHaveBeenCalled();
    // What is already there stays as it was.
    expect(get(wrapper, 'knowledge-new').element.disabled).toBe(false);
    expect(wrapper.emitted('summary').at(-1)[0].aiBlocked).toBe(
      'provider_missing'
    );
  });

  it('says where an article came from and organizes what has no subject', async () => {
    listItems({ unfiled: 3 });
    CrmKnowledgeItemsAPI.organize.mockResolvedValue({
      data: { payload: { count: 3 } },
    });
    const wrapper = await mountBase();
    expect(get(wrapper, 'knowledge-from-file').text()).toBe(
      'CRM_KNOWLEDGE.TOPICS.FROM_FILE'
    );

    await press(wrapper, 'knowledge-organize');
    await press(wrapper, 'dialog-confirm');

    expect(CrmKnowledgeItemsAPI.organize).toHaveBeenCalled();
    expect(mocks.alert).toHaveBeenCalledWith('CRM_KNOWLEDGE.ORGANIZE.STARTED');
    expect(all(wrapper, 'knowledge-organize')).toHaveLength(0);
  });
});
