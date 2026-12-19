import {
  COLUMN_GAP,
  START_NODE,
  arrangeFlow,
  autoLayout,
  ensurePositions,
  freeSpot,
  startPosition,
} from './layout';

const block = (id, extra = {}) => ({ id, type: 'message', next: '', ...extra });

// start -> a -> (b, c by the menu); d is reached by nobody.
const flow = () => ({
  triggers: [],
  start: 'a',
  blocks: [
    block('d'),
    {
      id: 'a',
      type: 'menu',
      options: [
        { title: 'B', next: 'b' },
        { title: 'C', next: 'c' },
      ],
      failed_next: '',
      timeout_next: '',
    },
    block('b'),
    block('c', { next: 'a' }),
  ],
});

describe('chatbot canvas layout', () => {
  it('lays blocks out by how far they are from the start', () => {
    const places = autoLayout(flow());
    expect(places.a).toEqual({ x: 0, y: 0 });
    expect(places.b.x).toBe(COLUMN_GAP);
    expect(places.c.x).toBe(COLUMN_GAP);
    expect(places.c.y).toBeGreaterThan(places.b.y);
    // Nobody leads to "d": it goes under the first column.
    expect(places.d.x).toBe(0);
    expect(places.d.y).toBeGreaterThan(0);
  });

  it('sends every line right, except the ones going back', () => {
    // a -> b -> c, and a -> c straight: c goes right of b, not under it.
    const places = autoLayout({
      triggers: [],
      start: 'a',
      blocks: [
        {
          id: 'a',
          type: 'condition',
          conditions: [],
          next: 'b',
          else_next: 'c',
        },
        block('b', { next: 'c' }),
        block('c', { next: 'a' }),
      ],
    });
    expect(places.a.x).toBe(0);
    expect(places.b.x).toBe(COLUMN_GAP);
    expect(places.c.x).toBe(COLUMN_GAP * 2);
    // c follows b on its row.
    expect(places.c.y).toBe(places.b.y);
  });

  it('gives places only to the blocks that have none', () => {
    const none = ensurePositions(flow());
    expect(none.blocks.every(item => item.position)).toBe(true);
    expect(none.blocks.find(item => item.id === 'a').position).toEqual({
      x: 0,
      y: 0,
    });

    const placed = arrangeFlow(flow());
    expect(ensurePositions(placed)).toBe(placed);

    const some = {
      ...placed,
      blocks: [...placed.blocks.slice(0, 3), block('e')],
    };
    const result = ensurePositions(some);
    result.blocks.slice(0, 3).forEach((item, index) => {
      expect(item.position).toEqual(some.blocks[index].position);
    });
    const added = result.blocks[3].position;
    const others = result.blocks.slice(0, 3).map(item => item.position);
    expect(others).not.toContainEqual(added);
  });

  it('finds a free place right of a block, below anything there', () => {
    const blocks = [
      block('a', { position: { x: 0, y: 0 } }),
      block('b', { position: { x: COLUMN_GAP, y: 0 } }),
    ];
    const spot = freeSpot(blocks, blocks[0]);
    expect(spot.x).toBe(COLUMN_GAP);
    expect(spot.y).toBeGreaterThan(120);
    expect(freeSpot([], null)).toEqual({ x: 0, y: 0 });
  });

  it('puts the start left of the first block', () => {
    const placed = arrangeFlow(flow());
    expect(startPosition(placed).x).toBeLessThan(0);
    expect(startPosition({ blocks: [], start: null })).toEqual({
      x: -320,
      y: 0,
    });
    expect(START_NODE).toBe('__start');
  });
});
