import {
  appendPage,
  applyTask,
  buildColumns,
  filterParams,
  hasActiveFilters,
  isStale,
  locateTask,
  matchesFilters,
  removeTask,
  restoreTask,
  serverIndexFor,
  settleMove,
  shiftTotals,
} from './boardState';

const stages = [{ id: 1 }, { id: 2 }];

const card = (id, stageId, position, extra = {}) => ({
  id,
  stage_id: stageId,
  position,
  title: `Card ${id}`,
  assignee: null,
  priority: null,
  contact: null,
  updated_at: '2026-12-10T10:00:00Z',
  ...extra,
});

const ids = column => column.tasks.map(task => task.id);
const positions = column => column.tasks.map(task => task.position);

const board = () =>
  buildColumns(
    stages,
    [card(12, 1, 1), card(11, 1, 0), card(13, 1, 2), card(21, 2, 0)],
    { 1: 3, 2: 1 }
  );

describe('boardState', () => {
  describe('buildColumns', () => {
    it('groups the cards by stage, sorted by position', () => {
      const columns = board();

      expect(ids(columns[1])).toEqual([11, 12, 13]);
      expect(ids(columns[2])).toEqual([21]);
      expect(columns[1].total).toBe(3);
      expect(columns[2].page).toBe(1);
    });

    it('ignores cards of unknown stages', () => {
      const columns = buildColumns(stages, [card(1, 9, 0)]);

      expect(ids(columns[1])).toEqual([]);
      expect(columns[1].total).toBe(0);
    });
  });

  describe('locateTask', () => {
    it('finds the column and index of a card', () => {
      const found = locateTask(board(), 13);

      expect(found.stageId).toBe(1);
      expect(found.index).toBe(2);
      expect(found.task.id).toBe(13);
    });

    it('returns null for an unknown card', () => {
      expect(locateTask(board(), 99)).toBeNull();
    });
  });

  describe('realtime changes', () => {
    it('adds a created card at its position and pushes the others down', () => {
      const columns = board();

      applyTask(columns, card(14, 1, 1));

      expect(ids(columns[1])).toEqual([11, 14, 12, 13]);
      expect(positions(columns[1])).toEqual([0, 1, 2, 3]);
      expect(columns[1].total).toBe(4);
    });

    it('moves an updated card to another column and closes the gap', () => {
      const columns = board();

      applyTask(columns, card(11, 2, 1));

      expect(ids(columns[1])).toEqual([12, 13]);
      expect(positions(columns[1])).toEqual([0, 1]);
      expect(ids(columns[2])).toEqual([21, 11]);
      expect(columns[1].total).toBe(2);
      expect(columns[2].total).toBe(2);
    });

    it('applies the same event twice without duplicating the card', () => {
      const columns = board();
      const event = card(14, 2, 0);

      applyTask(columns, event);
      applyTask(columns, { ...event });

      expect(ids(columns[2])).toEqual([14, 21]);
      expect(columns[2].total).toBe(2);
    });

    it('drops a card that no longer matches the filters', () => {
      const columns = board();

      applyTask(columns, card(12, 1, 1), { visible: false });

      expect(ids(columns[1])).toEqual([11, 13]);
      expect(columns[1].total).toBe(2);
    });

    it('only counts a card that lands after the loaded page', () => {
      const columns = board();
      columns[2].total = 60;

      applyTask(columns, card(30, 2, 55));

      expect(ids(columns[2])).toEqual([21]);
      expect(columns[2].total).toBe(61);
    });

    it('removes a deleted card and updates the counters', () => {
      const columns = board();

      const removed = removeTask(columns, 11);

      expect(removed.stageId).toBe(1);
      expect(ids(columns[1])).toEqual([12, 13]);
      expect(positions(columns[1])).toEqual([0, 1]);
      expect(columns[1].total).toBe(2);
      expect(removeTask(columns, 99)).toBeNull();
    });

    it('detects events older than the card shown on the board', () => {
      const columns = board();

      expect(
        isStale(columns, card(11, 2, 0, { updated_at: '2026-12-09T10:00:00Z' }))
      ).toBe(true);
      expect(
        isStale(columns, card(11, 2, 0, { updated_at: '2026-12-11T10:00:00Z' }))
      ).toBe(false);
      expect(isStale(columns, card(99, 2, 0))).toBe(false);
    });
  });

  describe('serverIndexFor', () => {
    it('places the card right after the visible card above it', () => {
      const target = [card(21, 2, 0), card(11, 1, 0), card(22, 2, 1)];

      expect(serverIndexFor(target, 1, target[1], false)).toBe(1);
    });

    it('uses the card below when the card is dropped on top', () => {
      const target = [card(11, 1, 0), card(22, 2, 4)];

      expect(serverIndexFor(target, 0, target[0], false)).toBe(4);
    });

    it('discounts the card itself when moving down inside a column', () => {
      // Column was 11(0) 12(1) 13(2); card 11 dropped after 13.
      const list = [card(12, 1, 1), card(13, 1, 2), card(11, 1, 0)];

      expect(serverIndexFor(list, 2, list[2], true)).toBe(2);
    });

    it('returns 0 for an empty column', () => {
      const list = [card(11, 1, 0)];

      expect(serverIndexFor(list, 0, list[0], false)).toBe(0);
    });
  });

  describe('optimistic moves', () => {
    it('confirms a move between columns with the server card', () => {
      const columns = board();
      const dragged = columns[1].tasks.shift();
      columns[2].tasks.push(dragged);
      shiftTotals(columns, 1, 2);

      settleMove(columns, card(11, 2, 1), 1, 0);

      expect(ids(columns[1])).toEqual([12, 13]);
      expect(positions(columns[1])).toEqual([0, 1]);
      expect(ids(columns[2])).toEqual([21, 11]);
      expect(positions(columns[2])).toEqual([0, 1]);
      expect(columns[1].total).toBe(2);
      expect(columns[2].total).toBe(2);
    });

    it('confirms a move inside a column', () => {
      const columns = board();
      const [first, second, third] = columns[1].tasks;
      columns[1].tasks.splice(0, 3, second, third, first);

      settleMove(columns, card(11, 1, 2), 1, 0);

      expect(ids(columns[1])).toEqual([12, 13, 11]);
      expect(positions(columns[1])).toEqual([0, 1, 2]);
    });

    it('puts the card back where it was when the move fails', () => {
      const columns = board();
      const dragged = columns[1].tasks.splice(1, 1)[0];
      columns[2].tasks.unshift(dragged);
      shiftTotals(columns, 1, 2);

      shiftTotals(columns, 2, 1);
      restoreTask(columns, dragged, 1);

      expect(ids(columns[1])).toEqual([11, 12, 13]);
      expect(ids(columns[2])).toEqual([21]);
      expect(columns[1].total).toBe(3);
      expect(columns[2].total).toBe(1);
    });
  });

  describe('appendPage', () => {
    it('adds only the cards the column does not show yet', () => {
      const columns = board();

      appendPage(columns[1], [card(13, 1, 2), card(15, 1, 3)]);

      expect(ids(columns[1])).toEqual([11, 12, 13, 15]);
    });
  });

  describe('filters', () => {
    const task = card(1, 1, 0, {
      title: 'Renovar contrato',
      priority: 'high',
      assignee: { id: 5 },
      contact: { name: 'Maria Souza', email: 'maria@example.com' },
    });

    it('matches the search on title, contact name and email', () => {
      expect(matchesFilters(task, { q: 'contrato' }, 5)).toBe(true);
      expect(matchesFilters(task, { q: 'SOUZA' }, 5)).toBe(true);
      expect(matchesFilters(task, { q: 'maria@' }, 5)).toBe(true);
      expect(matchesFilters(task, { q: 'outro' }, 5)).toBe(false);
    });

    it('matches assignee, priority and "only mine"', () => {
      expect(matchesFilters(task, { assigneeId: 5 }, 1)).toBe(true);
      expect(matchesFilters(task, { assigneeId: 6 }, 1)).toBe(false);
      expect(matchesFilters(task, { assigneeId: 'none' }, 1)).toBe(false);
      expect(matchesFilters(task, { priority: 'high' }, 1)).toBe(true);
      expect(matchesFilters(task, { priority: 'none' }, 1)).toBe(false);
      expect(matchesFilters(task, { mine: true }, 5)).toBe(true);
      expect(matchesFilters(task, { mine: true }, 6)).toBe(false);
      expect(
        matchesFilters(card(2, 1, 0), { assigneeId: 'none', priority: 'none' })
      ).toBe(true);
    });

    it('builds the query params of the active filters only', () => {
      expect(filterParams({ q: '  ', assigneeId: null, mine: false })).toEqual(
        {}
      );
      expect(
        filterParams({
          q: ' ana ',
          assigneeId: 'none',
          priority: 'low',
          mine: true,
        })
      ).toEqual({ q: 'ana', assignee_id: 'none', priority: 'low', mine: true });
      expect(hasActiveFilters({ q: '' })).toBe(false);
      expect(hasActiveFilters({ mine: true })).toBe(true);
    });
  });
});
