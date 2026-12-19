import {
  answersForField,
  attributeTypes,
  blockExits,
  cleanFlow,
  createBlock,
  duplicateBlock,
  emptyFlow,
  insertBlock,
  moveBlock,
  newBlockId,
  normalizeFlow,
  problemsByBlock,
  removeBlock,
  setExit,
  splitMinutes,
  toInteger,
  visibleExits,
  waitSeconds,
} from './flow';

const menu = {
  id: 'menu_1',
  type: 'menu',
  text: 'Pick one',
  options: [
    { title: 'Sales', next: 'msg' },
    { title: 'Support', next: '' },
  ],
  failed_next: 'msg',
  timeout_next: '',
};
const message = { id: 'msg', type: 'message', text: 'Hi', next: '' };
const flow = () => ({
  triggers: [{ type: 'any_message' }],
  start: 'menu_1',
  blocks: [JSON.parse(JSON.stringify(menu)), { ...message }],
});

describe('chatbot flow helpers', () => {
  it('fills a missing or broken flow', () => {
    expect(normalizeFlow(null)).toEqual(emptyFlow());
    expect(normalizeFlow({ blocks: 'x', start: 'a' })).toEqual({
      triggers: [],
      start: 'a',
      blocks: [],
    });
  });

  it('makes block ids that never repeat', () => {
    const blocks = [{ id: 'menu_2' }, { id: 'menu_3' }];
    expect(newBlockId(blocks, 'menu')).toBe('menu_4');
    expect(newBlockId([], 'end')).toBe('end_1');
    expect(newBlockId(blocks, 'menu')).toMatch(/^[A-Za-z0-9_-]{1,40}$/);
  });

  it('creates each block type with its fields', () => {
    expect(createBlock([], 'wait')).toEqual({
      id: 'wait_1',
      type: 'wait',
      amount: 1,
      unit: 'hours',
      next: '',
      reply_next: '',
    });
    expect(createBlock([], 'menu').options).toEqual([{ title: '', next: '' }]);
  });

  it('lists menu options first, then the other exits', () => {
    expect(blockExits(menu)).toEqual([
      { key: 'option:0', target: 'msg' },
      { key: 'option:1', target: '' },
      { key: 'failed_next', target: 'msg' },
      { key: 'timeout_next', target: '' },
    ]);
    expect(blockExits({ type: 'end' })).toEqual([]);
  });

  it('hides unused optional exits on the card', () => {
    expect(visibleExits(menu).map(exit => exit.key)).toEqual([
      'option:0',
      'option:1',
      'failed_next',
    ]);
  });

  it('removes a block and every exit that led to it', () => {
    const result = removeBlock({ ...flow(), start: 'msg' }, 'msg');
    expect(result.start).toBeNull();
    expect(result.blocks).toHaveLength(1);
    expect(result.blocks[0].options[0].next).toBe('');
    expect(result.blocks[0].failed_next).toBe('');
  });

  it('inserts after a block and makes the first block the start', () => {
    const block = { id: 'end_3', type: 'end' };
    expect(
      insertBlock(flow(), block, 'menu_1').blocks.map(item => item.id)
    ).toEqual(['menu_1', 'end_3', 'msg']);
    expect(insertBlock(emptyFlow(), block).start).toBe('end_3');
  });

  it('duplicates a block with a new id right after it', () => {
    const result = duplicateBlock(flow(), 'menu_1');
    expect(result.blocks.map(item => item.id)).toEqual([
      'menu_1',
      'menu_3',
      'msg',
    ]);
    result.blocks[1].options[0].title = 'Changed';
    expect(result.blocks[0].options[0].title).toBe('Sales');
  });

  it('shows a copy a little off the block on the canvas', () => {
    const placed = {
      ...flow(),
      blocks: flow().blocks.map(item => ({
        ...item,
        position: { x: 10, y: 20 },
      })),
    };
    const result = duplicateBlock(placed, 'msg');
    expect(result.blocks[2].position).toEqual({ x: 50, y: 60 });
    expect(duplicateBlock(flow(), 'msg').blocks[2].position).toBeUndefined();
  });

  it('points one exit of a block at another block', () => {
    expect(setExit(menu, 'option:1', 'msg').options[1].next).toBe('msg');
    expect(setExit(menu, 'option:0', '').options[0].next).toBe('');
    expect(setExit(menu, 'failed_next', '').failed_next).toBe('');
    expect(setExit(menu, 'option:5', 'msg')).toBe(menu);
    // Only the exits that kind of block has.
    expect(setExit(menu, 'next', 'msg')).toBe(menu);
    expect(setExit(message, 'next', 'menu_1').next).toBe('menu_1');
  });

  it('moves blocks inside the list only', () => {
    expect(moveBlock(flow(), 'msg', -1).blocks[0].id).toBe('msg');
    const same = flow();
    expect(moveBlock(same, 'msg', 1)).toBe(same);
  });

  it('groups problems by block', () => {
    expect(
      problemsByBlock([
        { block_id: 'a', message: 'one' },
        { block_id: 'a', message: 'two' },
        { message: 'flow' },
      ])
    ).toEqual({ a: ['one', 'two'], '': ['flow'] });
  });

  it('knows what each field can keep', () => {
    const types = attributeTypes([
      {
        attribute_model: 'contact_attribute',
        attribute_key: 'city',
        attribute_display_type: 'text',
      },
      {
        attribute_model: 'conversation_attribute',
        attribute_key: 'paid',
        attribute_display_type: 'checkbox',
      },
    ]);
    expect(types).toEqual({
      'contact.custom.city': 'text',
      'conversation.custom.paid': 'checkbox',
    });
    expect(answersForField('contact.email', types)).toEqual(['email']);
    expect(answersForField('conversation.custom.paid', types)).toEqual([]);
    expect(answersForField('contact.custom.gone', types)).toEqual([]);
    expect(answersForField('', types)).toBeNull();
  });

  it('converts numbers typed by people', () => {
    expect(waitSeconds({ amount: 2, unit: 'hours' })).toBe(7200);
    expect(toInteger('')).toBeNull();
    expect(toInteger('abc')).toBeNull();
    expect(toInteger('12')).toBe(12);
    expect(splitMinutes(1380)).toEqual({ amount: 23, unit: 'hours' });
    expect(splitMinutes(2880)).toEqual({ amount: 2, unit: 'days' });
    expect(splitMinutes(90)).toEqual({ amount: 90, unit: 'minutes' });
    expect(splitMinutes(null)).toEqual({ amount: '', unit: 'hours' });
  });

  it('drops empty exits before saving', () => {
    expect(cleanFlow(flow()).blocks).toEqual([
      {
        id: 'menu_1',
        type: 'menu',
        text: 'Pick one',
        options: [{ title: 'Sales', next: 'msg' }, { title: 'Support' }],
        failed_next: 'msg',
      },
      { id: 'msg', type: 'message', text: 'Hi' },
    ]);
  });
});
