// Where each block of a flow ({ start, blocks }) sits on the board, for
// chatbots and follow-ups. A block keeps `position: { x, y }` in the flow JSON;
// the engine ignores it. Flows made before the board have none and get a
// layered layout: the first block on the left, the blocks it leads to in the
// columns to the right.

export const START_NODE = '__start';
export const COLUMN_GAP = 340;
export const ROW_GAP = 48;
const START_OFFSET = 320;
const STEP = 40;

export const hasPosition = block =>
  Number.isFinite(block?.position?.x) && Number.isFinite(block?.position?.y);

// A box is 256 px wide; a new one, ~150 px tall.
const NODE_WIDTH = 256;
const NEW_HEIGHT = 150;

const round = value => Math.round(value);
export const roundPosition = ({ x, y }) => ({ x: round(x), y: round(y) });

const withPositions = (flow, positions) => ({
  ...flow,
  blocks: flow.blocks.map(block =>
    positions[block.id] ? { ...block, position: positions[block.id] } : block
  ),
});

// The "start" node sits left of the first block.
export const startPosition = flow => {
  const first = flow.blocks.find(block => block.id === flow.start);
  if (hasPosition(first)) {
    return { x: first.position.x - START_OFFSET, y: first.position.y };
  }
  return { x: -START_OFFSET, y: 0 };
};

// `exitsOf(block)` gives the exits that make the columns: [{ key, target }];
// `shownExits(block)`, the ones drawn on the box, when there are more.
export const createFlowLayout = (exitsOf, shownExits = exitsOf) => {
  // About how tall a node is, so the rows of a column do not overlap.
  const nodeHeight = block => 96 + shownExits(block).length * 28;

  // Columns by the longest way from `start` (lines going back to an earlier
  // block are left out), so every line goes to the right. Rows follow the walk
  // from `start`, then the blocks left unreached.
  const walk = flow => {
    const byId = Object.fromEntries(
      flow.blocks.map(block => [block.id, block])
    );
    const state = {};
    const preorder = [];
    const postorder = [];
    const forward = {};
    const parent = {};
    const visit = root => {
      // [id, exits left to look at]
      const stack = [[root, null]];
      state[root] = 'open';
      preorder.push(root);
      forward[root] = [];
      while (stack.length) {
        const top = stack[stack.length - 1];
        if (!top[1]) {
          top[1] = exitsOf(byId[top[0]])
            .map(exit => exit.target)
            .filter(target => byId[target]);
        }
        const target = top[1].shift();
        if (target === undefined) {
          state[top[0]] = 'done';
          postorder.push(top[0]);
          stack.pop();
        } else if (!state[target]) {
          forward[top[0]].push(target);
          parent[target] = top[0];
          state[target] = 'open';
          preorder.push(target);
          forward[target] = [];
          stack.push([target, null]);
        } else if (state[target] === 'done') {
          forward[top[0]].push(target);
        }
      }
    };
    if (byId[flow.start]) visit(flow.start);
    flow.blocks.forEach(block => {
      if (!state[block.id]) visit(block.id);
    });

    const depth = {};
    [...postorder].reverse().forEach(id => {
      depth[id] = depth[id] || 0;
      forward[id].forEach(target => {
        depth[target] = Math.max(depth[target] || 0, depth[id] + 1);
      });
    });
    return { depth, parent, order: preorder, byId };
  };

  // { id => { x, y } } for every block. A block stays on the row of the block
  // that leads to it when its column has room there.
  const autoLayout = flow => {
    const { depth, parent, order, byId } = walk(flow);
    const bottom = {};
    const result = {};
    order.forEach(id => {
      const column = depth[id];
      const wanted = result[parent[id]]?.y || 0;
      const y = Math.max(bottom[column] || 0, wanted);
      result[id] = { x: column * COLUMN_GAP, y };
      bottom[column] = y + nodeHeight(byId[id]) + ROW_GAP;
    });
    return result;
  };

  const arrangeFlow = flow => withPositions(flow, autoLayout(flow));

  // No other box under a new one.
  const isFree = (blocks, spot) =>
    !blocks.some(
      block =>
        hasPosition(block) &&
        Math.abs(block.position.x - spot.x) < NODE_WIDTH + 24 &&
        spot.y < block.position.y + nodeHeight(block) + 24 &&
        spot.y + NEW_HEIGHT + 24 > block.position.y
    );

  // A free place for a new block: right of `near`, or under all the others.
  const freeSpot = (blocks, near = null) => {
    const placed = blocks.filter(hasPosition);
    let spot;
    if (near && hasPosition(near)) {
      spot = { x: near.position.x + COLUMN_GAP, y: near.position.y };
    } else if (placed.length) {
      spot = {
        x: Math.min(...placed.map(block => block.position.x)),
        y: Math.max(
          ...placed.map(block => block.position.y + nodeHeight(block))
        ),
      };
      spot.y += ROW_GAP;
    } else {
      spot = { x: 0, y: 0 };
    }
    while (!isFree(blocks, spot)) spot = { ...spot, y: spot.y + STEP };
    return roundPosition(spot);
  };

  // Every block with a place: all laid out when none has one, the missing ones
  // under the others otherwise. Blocks that already have a place keep it.
  const ensurePositions = flow => {
    if (flow.blocks.every(hasPosition)) return flow;
    if (!flow.blocks.some(hasPosition)) return arrangeFlow(flow);
    const blocks = [...flow.blocks];
    blocks.forEach((block, index) => {
      if (!hasPosition(block)) {
        blocks[index] = { ...block, position: freeSpot(blocks) };
      }
    });
    return { ...flow, blocks };
  };

  return { nodeHeight, autoLayout, arrangeFlow, freeSpot, ensurePositions };
};
