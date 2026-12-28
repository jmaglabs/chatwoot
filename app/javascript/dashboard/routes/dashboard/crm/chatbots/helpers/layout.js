import { createFlowLayout } from '../../flowBoard/layout';
import { blockExits } from './flow';

// The board layout (see flowBoard/layout) over the exits of chatbot blocks.
export {
  COLUMN_GAP,
  ROW_GAP,
  START_NODE,
  hasPosition,
  roundPosition,
  startPosition,
} from '../../flowBoard/layout';

export const {
  nodeHeight,
  autoLayout,
  arrangeFlow,
  freeSpot,
  ensurePositions,
} = createFlowLayout(blockExits);
