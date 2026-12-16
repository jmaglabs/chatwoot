import { NO_VALUE } from './constants';

// Local copy of a funnel board, one column per stage:
//   { [stageId]: { tasks: [...sorted by position], total, page } }
// `total` is the number of cards of the stage that match the filters on the
// server; `tasks` holds the pages loaded so far.
//
// Positions follow the server rules (CrmTask#place!): they are 0..n-1 inside a
// stage, a card leaving a stage pulls the cards below it up by one and a card
// entering a stage at index i pushes the cards from i down by one.

export const byPosition = (first, second) =>
  first.position - second.position || first.id - second.id;

export const buildColumns = (stages, tasks = [], stageCounts = {}) => {
  const columns = {};
  stages.forEach(stage => {
    columns[stage.id] = {
      tasks: [],
      total: Number(stageCounts[stage.id] || 0),
      page: 1,
    };
  });
  tasks.forEach(task => {
    columns[task.stage_id]?.tasks.push(task);
  });
  Object.values(columns).forEach(column => column.tasks.sort(byPosition));
  return columns;
};

export const locateTask = (columns, taskId) => {
  const stageId = Object.keys(columns).find(key =>
    columns[key].tasks.some(task => task.id === taskId)
  );
  if (stageId === undefined) return null;

  const column = columns[stageId];
  const index = column.tasks.findIndex(task => task.id === taskId);
  return { stageId: Number(stageId), column, index, task: column.tasks[index] };
};

const closeGap = (tasks, position) => {
  tasks.forEach(task => {
    if (task.position > position) task.position -= 1;
  });
};

const openGap = (tasks, position) => {
  tasks.forEach(task => {
    if (task.position >= position) task.position += 1;
  });
};

const insertSorted = (column, task) => {
  const index = column.tasks.findIndex(other => byPosition(task, other) < 0);
  column.tasks.splice(index === -1 ? column.tasks.length : index, 0, task);
};

// Cards of a column that is not fully loaded are only inserted when they land
// inside the loaded part; the others show up with "load more".
const landsInLoadedPart = (column, task) => {
  if (column.tasks.length >= column.total) return true;
  const lastLoaded = column.tasks[column.tasks.length - 1];
  return !!lastLoaded && task.position <= lastLoaded.position;
};

export const removeTask = (columns, taskId) => {
  const found = locateTask(columns, taskId);
  if (!found) return null;

  const { column, index, task } = found;
  column.tasks.splice(index, 1);
  column.total = Math.max(0, column.total - 1);
  closeGap(column.tasks, task.position);
  return found;
};

// Applies a card coming from the server (realtime event or API response).
// `visible` is false when the card does not match the board filters anymore.
export const applyTask = (columns, task, { visible = true } = {}) => {
  removeTask(columns, task.id);
  const column = columns[task.stage_id];
  if (!column) return;

  openGap(column.tasks, task.position);
  if (!visible) return;

  if (landsInLoadedPart(column, task)) insertSorted(column, task);
  column.total += 1;
};

// Index the server expects (0 = top, among the other cards of the stage) for a
// card dropped at `newIndex` of `list`. The list may hide cards (filters or
// pages not loaded), so the card goes right after the visible card above it.
export const serverIndexFor = (list, newIndex, task, sameStage) => {
  const indexWithoutTask = neighbour =>
    neighbour.position -
    (sameStage && task.position < neighbour.position ? 1 : 0);

  const above = list[newIndex - 1];
  if (above) return indexWithoutTask(above) + 1;

  const below = list[newIndex + 1];
  if (below) return indexWithoutTask(below);

  return 0;
};

// Puts a card back where it was before an optimistic move.
export const restoreTask = (columns, task, fromStageId) => {
  const found = locateTask(columns, task.id);
  if (found) found.column.tasks.splice(found.index, 1);

  const column = columns[fromStageId];
  if (column) insertSorted(column, task);
};

// Confirms an optimistic move with the card returned by the server: the old
// slot closes, the new one opens. Counters were already moved by the caller.
export const settleMove = (columns, task, fromStageId, oldPosition) => {
  const found = locateTask(columns, task.id);
  if (found) found.column.tasks.splice(found.index, 1);

  if (columns[fromStageId]) closeGap(columns[fromStageId].tasks, oldPosition);

  const target = columns[task.stage_id];
  if (!target) return;
  openGap(target.tasks, task.position);
  insertSorted(target, task);
};

// Moves one card from the counter of a column to another.
export const shiftTotals = (columns, fromStageId, toStageId) => {
  if (fromStageId === toStageId) return;
  if (columns[fromStageId]) {
    columns[fromStageId].total = Math.max(0, columns[fromStageId].total - 1);
  }
  if (columns[toStageId]) columns[toStageId].total += 1;
};

// True when the board already shows a newer version of the card, so an event
// that arrives late does not undo a later change.
export const isStale = (columns, task) => {
  const local = locateTask(columns, task.id)?.task;
  if (!local?.updated_at || !task.updated_at) return false;
  return new Date(task.updated_at) < new Date(local.updated_at);
};

// Adds the cards of a "load more" page that the board does not show yet.
export const appendPage = (column, tasks) => {
  tasks.forEach(task => {
    if (!column.tasks.some(other => other.id === task.id)) {
      insertSorted(column, task);
    }
  });
};

export const matchesFilters = (task, filters, currentUserId) => {
  const { q, assigneeId, priority, mine } = filters;
  const assignee = task.assignee?.id;

  if (mine && assignee !== currentUserId) return false;
  if (assigneeId === NO_VALUE && assignee) return false;
  if (assigneeId && assigneeId !== NO_VALUE && assignee !== assigneeId) {
    return false;
  }
  if (priority === NO_VALUE && task.priority) return false;
  if (priority && priority !== NO_VALUE && task.priority !== priority) {
    return false;
  }

  const term = (q || '').trim().toLowerCase();
  if (!term) return true;
  return [task.title, task.contact?.name, task.contact?.email].some(value =>
    (value || '').toLowerCase().includes(term)
  );
};

export const filterParams = filters => {
  const params = {};
  const q = (filters.q || '').trim();
  if (q) params.q = q;
  if (filters.assigneeId) params.assignee_id = filters.assigneeId;
  if (filters.priority) params.priority = filters.priority;
  if (filters.mine) params.mine = true;
  return params;
};

export const hasActiveFilters = filters =>
  Object.keys(filterParams(filters)).length > 0;
