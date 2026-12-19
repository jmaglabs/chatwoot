import { defineComponent } from 'vue';
import { mount } from '@vue/test-utils';
import { useChatbotEditor } from './useChatbotEditor';
import { START_NODE } from '../helpers/layout';

const setup = () => {
  let editor;
  mount(
    defineComponent({
      setup() {
        editor = useChatbotEditor();
        return () => null;
      },
    })
  );
  return editor;
};

const saved = () => ({
  triggers: [{ type: 'any_message' }],
  start: 'menu_1',
  blocks: [
    {
      id: 'menu_1',
      type: 'menu',
      text: 'Pick one',
      options: [{ title: 'Sales', next: '' }],
      failed_next: '',
      timeout_next: '',
    },
    { id: 'message_1', type: 'message', text: 'Hi', next: '' },
  ],
});

describe('useChatbotEditor on the canvas', () => {
  it('places old chatbots on load, keeping saved places', () => {
    const editor = setup();
    editor.load(saved());
    expect(editor.blocks.value.every(block => block.position)).toBe(true);

    const placed = saved();
    placed.blocks[0].position = { x: 500, y: 40 };
    placed.blocks[1].position = { x: 900, y: 40 };
    editor.load(placed);
    expect(editor.blocks.value[0].position).toEqual({ x: 500, y: 40 });
  });

  it('links an exit to a block, and unlinks it', () => {
    const editor = setup();
    editor.load(saved());

    editor.connect('menu_1', 'option:0', 'message_1');
    expect(editor.blocks.value[0].options[0].next).toBe('message_1');
    editor.connect('menu_1', 'failed_next', 'message_1');
    expect(editor.blocks.value[0].failed_next).toBe('message_1');
    editor.connect('menu_1', 'option:0', '');
    expect(editor.blocks.value[0].options[0].next).toBe('');

    // Not to itself, nor to a block that does not exist.
    editor.connect('message_1', 'next', 'message_1');
    editor.connect('message_1', 'next', 'nope');
    expect(editor.blocks.value[1].next).toBe('');

    editor.connect(START_NODE, 'start', 'message_1');
    expect(editor.flow.value.start).toBe('message_1');
  });

  it('keeps where a block was dropped, in whole pixels', () => {
    const editor = setup();
    editor.load(saved());
    editor.setPosition('message_1', { x: 10.4, y: 99.6 });
    expect(editor.blocks.value[1].position).toEqual({ x: 10, y: 100 });
  });

  it('adds a block where it was asked, or next to another one', () => {
    const editor = setup();
    editor.load(saved());
    const dropped = editor.add('end', null, { x: 700.2, y: 300 });
    expect(dropped.position).toEqual({ x: 700, y: 300 });

    const next = editor.add('question', 'message_1');
    const after = editor.blocks.value.find(block => block.id === 'message_1');
    expect(next.position.x).toBeGreaterThan(after.position.x);
    expect(editor.selectedId.value).toBe(next.id);
  });

  it('lays the whole flow out again on "arrange"', () => {
    const editor = setup();
    const placed = saved();
    placed.blocks[0].position = { x: 5000, y: 5000 };
    placed.blocks[1].position = { x: -5000, y: 5000 };
    editor.load(placed);
    editor.arrange();
    expect(editor.blocks.value[0].position).toEqual({ x: 0, y: 0 });
  });
});
