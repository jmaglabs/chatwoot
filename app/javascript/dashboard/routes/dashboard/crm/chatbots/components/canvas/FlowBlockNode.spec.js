import { ref } from 'vue';
import { mount } from '@vue/test-utils';
import FlowBlockNode from './FlowBlockNode.vue';

const editor = {
  errors: ref({}),
  lookups: {
    chatbots: ref([]),
    teams: ref([]),
    agents: ref([]),
  },
  blockName: id => `2. ${id}`,
  duplicate: vi.fn(),
  remove: vi.fn(),
};

const menu = {
  id: 'menu_1',
  type: 'menu',
  text: 'Pick one',
  options: [
    { title: 'Sales', next: 'message_1' },
    { title: '', next: '' },
  ],
  failed_next: '',
  timeout_next: '',
};

const mountNode = (data = {}) =>
  mount(FlowBlockNode, {
    props: { id: 'menu_1', data: { block: menu, number: 1, ...data } },
    global: {
      provide: { chatbotEditor: editor },
      stubs: { Handle: { props: ['id'], template: '<i :data-handle="id" />' } },
    },
  });

describe('FlowBlockNode', () => {
  beforeEach(() => {
    vi.clearAllMocks();
    editor.errors.value = {};
  });

  it('has one point for every exit, linked or not', () => {
    const wrapper = mountNode();
    const handles = wrapper
      .findAll('[data-handle]')
      .map(item => item.attributes('data-handle'));
    expect(handles).toEqual([
      'in',
      'option:0',
      'option:1',
      'failed_next',
      'timeout_next',
    ]);
    expect(wrapper.findAll('[data-test="node-exit"]')).toHaveLength(4);
    expect(wrapper.text()).toContain('Sales');
  });

  it('duplicates and deletes from the box', async () => {
    const wrapper = mountNode({ isSelected: true });
    await wrapper.get('[data-test="node-duplicate"]').trigger('click');
    await wrapper.get('[data-test="node-delete"]').trigger('click');
    expect(editor.duplicate).toHaveBeenCalledWith('menu_1');
    expect(editor.remove).toHaveBeenCalledWith('menu_1');
  });

  it('shows its problems in red', () => {
    editor.errors.value = { menu_1: ['Add a text'] };
    const wrapper = mountNode();
    expect(wrapper.get('[data-test="node-problems"]').text()).toBe(
      'Add a text'
    );
    expect(wrapper.get('[data-test="flow-node"]').classes()).toContain(
      'border-n-ruby-8'
    );
  });
});
