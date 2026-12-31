import { flushPromises, mount } from '@vue/test-utils';
import CrmKnowledgeItemsAPI from 'dashboard/api/crmKnowledgeItems';
import CrmKnowledgeFilesAPI from 'dashboard/api/crmKnowledgeFiles';
import CrmKnowledgeBase from '../components/CrmKnowledgeBase.vue';

const mocks = vi.hoisted(() => ({ alert: vi.fn() }));

vi.mock('dashboard/composables', () => ({ useAlert: mocks.alert }));
vi.mock('dashboard/api/crmKnowledgeItems', () => ({
  default: {
    get: vi.fn(),
    create: vi.fn(),
    update: vi.fn(),
    delete: vi.fn(),
  },
}));

vi.mock('dashboard/api/crmKnowledgeFiles', () => ({
  default: { get: vi.fn() },
}));

vi.mock('dashboard/components-next/dialog/Dialog.vue', () => ({
  default: {
    props: ['title', 'description'],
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
    template: `<div>
      <div v-if="isOpen">
        <p data-testid="dialog-description">{{ description }}</p>
        <button type="button" data-testid="dialog-confirm" @click="$emit('confirm')" />
      </div>
      <slot name="description" /><slot />
    </div>`,
  },
}));

const item = (overrides = {}) => ({
  id: 1,
  title: 'Entrega',
  content: 'Até 5 dias úteis.',
  active: true,
  source: 'manual',
  ...overrides,
});

const mountBase = async (props = {}) => {
  const wrapper = mount(CrmKnowledgeBase, {
    props,
    global: { stubs: { Spinner: true, KnowledgeFileTextDialog: true } },
  });
  await flushPromises();
  return wrapper;
};

const rows = wrapper => wrapper.findAll('[data-testid="knowledge-row"]');

describe('CrmKnowledgeBase', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    CrmKnowledgeFilesAPI.get.mockResolvedValue({ data: { payload: [] } });
    CrmKnowledgeItemsAPI.get.mockResolvedValue({
      data: {
        payload: [
          item(),
          item({ id: 2, title: 'Garantia', content: 'Um ano.', active: false }),
        ],
        meta: { max_title: 150, max_content: 4000, max_items: 300 },
      },
    });
  });

  it('lists the articles with the counter and the switch state', async () => {
    const wrapper = await mountBase();

    expect(rows(wrapper)).toHaveLength(2);
    expect(rows(wrapper)[0].text()).toContain('Entrega');
    expect(rows(wrapper)[1].text()).toContain('CRM_KNOWLEDGE.OFF');
    const switches = wrapper.findAll('[data-testid="knowledge-active"]');
    expect(switches.map(row => row.attributes('aria-checked'))).toEqual([
      'true',
      'false',
    ]);
    expect(wrapper.get('[data-testid="knowledge-count"]').text()).toBe(
      'CRM_KNOWLEDGE.COUNT'
    );
  });

  it('marks the article that only one agent reads', async () => {
    CrmKnowledgeItemsAPI.get.mockResolvedValueOnce({
      data: {
        payload: [
          item(),
          item({ id: 2, crm_ai_agent_id: 3, crm_ai_agent_name: 'Luna' }),
        ],
      },
    });
    const wrapper = await mountBase();
    const marks = rows(wrapper).map(row =>
      row.find('[data-testid="knowledge-only-agent"]').exists()
    );
    expect(marks).toEqual([false, true]);
  });

  it('shows the empty state and a retry on load errors', async () => {
    CrmKnowledgeItemsAPI.get.mockResolvedValueOnce({ data: { payload: [] } });
    const empty = await mountBase();
    expect(empty.find('[data-testid="knowledge-empty"]').exists()).toBe(true);

    CrmKnowledgeItemsAPI.get.mockRejectedValueOnce(new Error('x'));
    const broken = await mountBase();
    expect(broken.get('[role="alert"]').text()).toBe(
      'CRM_KNOWLEDGE.LOAD_ERROR'
    );
    await broken.get('button').trigger('click');
    await flushPromises();
    expect(rows(broken)).toHaveLength(2);
  });

  it('filters by title or content, ignoring accents', async () => {
    const wrapper = await mountBase();

    await wrapper.setProps({ search: 'uteis' });
    expect(rows(wrapper)).toHaveLength(1);
    expect(rows(wrapper)[0].text()).toContain('Entrega');

    await wrapper.setProps({ search: 'nada' });
    expect(wrapper.find('[data-testid="knowledge-no-results"]').exists()).toBe(
      true
    );
  });

  it('creates an article and puts it first', async () => {
    CrmKnowledgeItemsAPI.create.mockResolvedValue({
      data: { payload: item({ id: 9, title: 'Frete', content: 'Grátis.' }) },
    });
    const wrapper = await mountBase();

    await wrapper.get('[data-testid="knowledge-new"]').trigger('click');
    await wrapper
      .get('input[data-testid="knowledge-title"]')
      .setValue(' Frete ');
    await wrapper
      .get('[data-testid="knowledge-content"] textarea')
      .setValue('Grátis.');
    await wrapper.get('[data-testid="knowledge-form"]').trigger('submit');
    await flushPromises();

    expect(CrmKnowledgeItemsAPI.create).toHaveBeenCalledWith({
      title: 'Frete',
      content: 'Grátis.',
      subject: null,
    });
    expect(rows(wrapper)[0].text()).toContain('Frete');
    expect(wrapper.find('[data-testid="knowledge-form"]').exists()).toBe(false);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_KNOWLEDGE.SAVED');
  });

  it('keeps the draft when the form is asked for again', async () => {
    const wrapper = await mountBase();

    wrapper.vm.openForm();
    await flushPromises();
    const title = () => wrapper.get('input[data-testid="knowledge-title"]');
    await title().setValue('Frete');
    wrapper.vm.openForm();
    await flushPromises();

    expect(title().element.value).toBe('Frete');
  });

  it('keeps the form and shows the server message when saving fails', async () => {
    CrmKnowledgeItemsAPI.update.mockRejectedValue({
      response: { data: { message: 'O título pode ter até 150 caracteres.' } },
    });
    const wrapper = await mountBase();

    await rows(wrapper)[0]
      .get('[data-testid="knowledge-edit"]')
      .trigger('click');
    expect(
      wrapper.get('input[data-testid="knowledge-title"]').element.value
    ).toBe('Entrega');
    await wrapper.get('[data-testid="knowledge-form"]').trigger('submit');
    await flushPromises();

    expect(CrmKnowledgeItemsAPI.update).toHaveBeenCalledWith(1, {
      title: 'Entrega',
      content: 'Até 5 dias úteis.',
      subject: null,
    });
    expect(mocks.alert).toHaveBeenCalledWith(
      'O título pode ter até 150 caracteres.'
    );
    expect(wrapper.find('[data-testid="knowledge-form"]').exists()).toBe(true);
  });

  it('turns an article off through the switch', async () => {
    CrmKnowledgeItemsAPI.update.mockResolvedValue({
      data: { payload: item({ active: false }) },
    });
    const wrapper = await mountBase();

    await wrapper
      .findAll('[data-testid="knowledge-active"]')[0]
      .trigger('click');
    await flushPromises();

    expect(CrmKnowledgeItemsAPI.update).toHaveBeenCalledWith(1, {
      active: false,
    });
    expect(
      wrapper
        .findAll('[data-testid="knowledge-active"]')[0]
        .attributes('aria-checked')
    ).toBe('false');
  });

  it('marks what an external AI wrote and reloads when a new version takes over', async () => {
    const written = item({
      id: 3,
      active: false,
      source: 'mcp',
      mcp_access_name: 'Claude',
      revision: 'abc',
      replaces_title: 'Entrega',
    });
    CrmKnowledgeItemsAPI.get.mockResolvedValueOnce({
      data: { payload: [item(), written] },
    });
    CrmKnowledgeItemsAPI.update.mockResolvedValue({
      data: { payload: { ...written, active: true, replaces_title: null } },
    });
    const wrapper = await mountBase();

    expect(wrapper.findAll('[data-testid="knowledge-by-mcp"]')).toHaveLength(1);
    expect(wrapper.findAll('[data-testid="knowledge-replaces"]')).toHaveLength(
      1
    );

    await wrapper
      .findAll('[data-testid="knowledge-active"]')[1]
      .trigger('click');
    await flushPromises();
    expect(CrmKnowledgeItemsAPI.update).toHaveBeenCalledWith(3, {
      active: true,
      revision: 'abc',
    });
    expect(CrmKnowledgeItemsAPI.get).toHaveBeenCalledTimes(2);
  });

  it('shows the current text when it changed after the page was opened', async () => {
    const waiting = text =>
      item({ active: false, source: 'mcp', content: text, revision: text });
    CrmKnowledgeItemsAPI.get
      .mockResolvedValueOnce({ data: { payload: [waiting('lido')] } })
      .mockResolvedValueOnce({
        data: {
          payload: [
            {
              ...waiting('novo'),
              replaces_title: 'Entrega',
              replaces_changed: true,
            },
          ],
        },
      });
    CrmKnowledgeItemsAPI.update.mockRejectedValue({
      response: { status: 409, data: { message: 'O texto mudou' } },
    });
    const wrapper = await mountBase();

    await wrapper.find('[data-testid="knowledge-active"]').trigger('click');
    await flushPromises();

    expect(wrapper.find('[data-testid="knowledge-row"]').text()).toContain(
      'novo'
    );
    expect(
      wrapper.find('[data-testid="knowledge-replaces-changed"]').exists()
    ).toBe(true);
  });

  it('deletes only after confirmation', async () => {
    CrmKnowledgeItemsAPI.delete.mockResolvedValue({});
    const wrapper = await mountBase();

    await rows(wrapper)[1]
      .get('[data-testid="knowledge-delete"]')
      .trigger('click');
    expect(CrmKnowledgeItemsAPI.delete).not.toHaveBeenCalled();
    await wrapper.get('[data-testid="dialog-confirm"]').trigger('click');
    await flushPromises();

    expect(CrmKnowledgeItemsAPI.delete).toHaveBeenCalledWith(2);
    expect(rows(wrapper)).toHaveLength(1);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_KNOWLEDGE.DELETED');
  });

  it('files an article under a subject, where it is in the list', async () => {
    CrmKnowledgeItemsAPI.update.mockResolvedValue({
      data: {
        payload: item({ id: 2, title: 'Garantia', subject: 'policies' }),
      },
    });
    const wrapper = await mountBase();

    await rows(wrapper)[1]
      .get('[data-testid="knowledge-subject"]')
      .setValue('policies');
    await flushPromises();

    expect(CrmKnowledgeItemsAPI.update).toHaveBeenCalledWith(2, {
      subject: 'policies',
    });
    expect(rows(wrapper)[1].text()).toContain('Garantia');
    expect(wrapper.emitted('subjects').at(-1)).toEqual([
      { none: 1, policies: 1 },
    ]);
    expect(mocks.alert).toHaveBeenCalledWith('CRM_AI_KNOWLEDGE.MOVED');
  });

  it('shows one subject, and what is added goes into it', async () => {
    CrmKnowledgeItemsAPI.get.mockResolvedValue({
      data: {
        payload: [
          item({ subject: 'sales' }),
          item({ id: 2, title: 'Garantia' }),
        ],
      },
    });
    const wrapper = await mountBase({ subject: 'sales' });

    expect(rows(wrapper)).toHaveLength(1);
    await wrapper.get('[data-testid="knowledge-new"]').trigger('click');
    expect(
      wrapper.get('[data-testid="knowledge-form-subject"] select').element.value
    ).toBe('sales');

    await wrapper.setProps({ subject: 'none' });
    expect(rows(wrapper)[0].text()).toContain('Garantia');
    await wrapper.setProps({ subject: 'numbers' });
    expect(wrapper.get('[data-testid="knowledge-no-results"]').text()).toBe(
      'CRM_AI_KNOWLEDGE.NOTHING_IN_SUBJECT'
    );
  });
});
