import { FIXED_REPLY_BRANCHES, LEGACY_ACTION_KINDS } from './constants';
import {
  START_NODE,
  createFlowLayout,
  roundPosition,
} from '../../flowBoard/layout';

// Helpers for the steps of a follow-up, a graph (same rules as the backend,
// Crm::Followups::StepGraph): { start, blocks }, where each step names the step
// its exits go to. An empty exit ends the flow. Lines never close a loop: only
// "repeat" goes back, a limited number of times. Every helper returns a new
// flow and never changes the one it receives.

const clone = value => JSON.parse(JSON.stringify(value));

const upgradeStep = step =>
  step.type === 'action' && LEGACY_ACTION_KINDS[step.kind]
    ? { ...step, kind: LEGACY_ACTION_KINDS[step.kind] }
    : step;

// The flow from the API, with renamed action kinds updated.
export const normalizeFlow = steps => ({
  start: steps?.start || '',
  blocks: clone(Array.isArray(steps?.blocks) ? steps.blocks : []).map(
    upgradeStep
  ),
});

export const findStep = (flow, id) =>
  flow.blocks.find(step => step.id === id) || null;

// Where a step leads, in screen order: [{ key, target }].
export const stepExits = step => {
  const exit = (key, target) => ({ key, target: target || '' });
  switch (step.type) {
    case 'condition':
      return ['yes', 'no'].map(key => exit(key, step[key]));
    case 'classify_reply':
      return [
        ...(step.categories || []).map(category => category.key),
        ...FIXED_REPLY_BRANCHES,
      ].map(key => exit(key, step.branches?.[key]));
    case 'end':
      return [];
    default:
      return [exit('next', step.next)];
  }
};

// The way back of a "repeat" step, drawn as a dashed line.
export const BACK = 'back';

// Every point of a step on the board.
export const boardExits = step =>
  step.type === 'repeat'
    ? [{ key: BACK, target: step.target_step_id || '' }, ...stepExits(step)]
    : stepExits(step);

export const setExit = (step, key, target) => {
  if (!boardExits(step).some(exit => exit.key === key)) return step;
  if (key === BACK) return { ...step, target_step_id: target };
  if (step.type === 'classify_reply') {
    return { ...step, branches: { ...step.branches, [key]: target } };
  }
  return { ...step, [key]: target };
};

export const { arrangeFlow, ensurePositions, freeSpot } = createFlowLayout(
  stepExits,
  boardExits
);

// Every step `id` leads to, itself included (the way back does not count).
export const idsFrom = (flow, id) => {
  const steps = Object.fromEntries(flow.blocks.map(step => [step.id, step]));
  const found = new Set();
  const pending = [id];
  while (pending.length) {
    const current = pending.pop();
    if (steps[current] && !found.has(current)) {
      found.add(current);
      pending.push(...stepExits(steps[current]).map(exit => exit.target));
    }
  }
  return found;
};

// Steps the start does not lead to: they never run.
export const looseIds = flow => {
  const linked = idsFrom(flow, flow.start);
  return new Set(
    flow.blocks.map(step => step.id).filter(id => !linked.has(id))
  );
};

// A line from `fromId` to `target` would come back to `fromId`.
export const wouldLoop = (flow, fromId, target) =>
  idsFrom(flow, target).has(fromId);

// Steps a "repeat" may go back to: the ones that lead to it. While it is not
// linked, any other step.
export const repeatTargets = (flow, id) => {
  const isLoose = looseIds(flow).has(id);
  return flow.blocks
    .map(step => step.id)
    .filter(
      target => target !== id && (isLoose || idsFrom(flow, target).has(id))
    );
};

// The steps in the order they run: each one after all that lead to it, the
// first exit first. The ones that never run come last.
export const stepsInOrder = flow => {
  const visited = new Set();
  const order = [];
  const visit = root => {
    const stack = [[root, false]];
    while (stack.length) {
      const [id, isDone] = stack.pop();
      const step = findStep(flow, id);
      if (isDone) {
        order.unshift(step);
      } else if (step && !visited.has(id)) {
        visited.add(id);
        stack.push([id, true]);
        stack.push(...stepExits(step).map(exit => [exit.target, false]));
      }
    }
  };
  visit(flow.start);
  return [...order, ...flow.blocks.filter(step => !visited.has(step.id))];
};

const ID_PREFIXES = {
  send_message: 'message',
  classify_reply: 'reply',
};

// A new id like "wait_3", unused in the flow (ids are 1-40 letters, digits,
// "_" or "-").
export const newStepId = (flow, type) => {
  const used = new Set(flow.blocks.map(step => step.id));
  const prefix = ID_PREFIXES[type] || type;
  let number = 1;
  while (used.has(`${prefix}_${number}`)) number += 1;
  return `${prefix}_${number}`;
};

// Selects start blank on purpose, so the user always picks the rule, the unit
// or the action.
const DEFAULTS = {
  wait: () => ({ amount: 1, unit: '', next: '' }),
  send_message: () => ({ content: '', next: '' }),
  condition: () => ({ rule: '', yes: '', no: '' }),
  classify_reply: () => ({
    mode: '',
    wait_up_to: { amount: 1, unit: '' },
    categories: [],
    branches: { other: '', no_reply: '' },
  }),
  action: () => ({ kind: '', next: '' }),
  repeat: () => ({ target_step_id: '', max_times: 1, next: '' }),
  end: () => ({}),
};

export const createStep = (flow, type) => ({
  id: newStepId(flow, type),
  type,
  ...DEFAULTS[type](),
});

export const replaceStep = (flow, step) => ({
  ...flow,
  blocks: flow.blocks.map(item => (item.id === step.id ? step : item)),
});

// Points an exit (or the start) at a step; '' leaves it empty.
export const connectSteps = (flow, fromId, key, target) => {
  if (fromId === START_NODE) return { ...flow, start: target };
  const step = findStep(flow, fromId);
  return step ? replaceStep(flow, setExit(step, key, target)) : flow;
};

// The step new ones go after when none is open: the last of the main path,
// before its "end". None when the path splits.
const lastStep = flow => {
  let step = findStep(flow, flow.start);
  const seen = new Set();
  while (step && !seen.has(step.id)) {
    seen.add(step.id);
    const next = findStep(flow, step.next);
    if (!next || next.type === 'end') break;
    step = next;
  }
  return step;
};

// Adds a step after `afterId` (or at the end of the main path). In the middle
// of a path it goes between the two steps; "end" has no exit to follow, so it
// comes in without a line there. Returns { flow, id }.
export const addStep = (flow, type, afterId = null) => {
  const after = findStep(flow, afterId) || lastStep(flow);
  let step = createStep(flow, type);
  const place = freeSpot(flow.blocks, after);
  const isFirst = !findStep(flow, flow.start);
  const follows = after && 'next' in setExit(after, 'next', '');
  const next = follows ? after.next || '' : '';
  if (next) {
    stepExits(step).forEach(exit => {
      step = setExit(step, exit.key, next);
    });
  }
  const canLink = follows && !(next && type === 'end');
  const added = {
    start: isFirst ? step.id : flow.start,
    blocks: [...flow.blocks, { ...step, position: place }],
  };
  return {
    flow: canLink ? connectSteps(added, after.id, 'next', step.id) : added,
    id: step.id,
  };
};

// Adds a step where a line was dropped, already linked to it.
export const addStepAt = (flow, type, from, position) => {
  const step = {
    ...createStep(flow, type),
    position: roundPosition(position),
  };
  const added = { ...flow, blocks: [...flow.blocks, step] };
  return {
    flow: connectSteps(added, from.id, from.key, step.id),
    id: step.id,
  };
};

// A copy with the same exits. Nothing leads to it yet, so it does not run.
export const duplicateStep = (flow, id) => {
  const source = findStep(flow, id);
  if (!source) return { flow, id: null };
  const copy = {
    ...clone(source),
    id: newStepId(flow, source.type),
    position: { x: source.position.x + 40, y: source.position.y + 40 },
  };
  return { flow: { ...flow, blocks: [...flow.blocks, copy] }, id: copy.id };
};

// Takes a step out. What led to it goes on to the step after it; when it had
// more than one path, those lines go away. "Repeat" steps that went back to it
// lose their target.
export const removeStep = (flow, id) => {
  const removed = findStep(flow, id);
  if (!removed) return flow;
  const next = removed.next || '';
  return {
    start: flow.start === id ? next : flow.start,
    blocks: flow.blocks
      .filter(step => step.id !== id)
      .map(step =>
        boardExits(step)
          .filter(exit => exit.target === id)
          .reduce(
            (result, exit) =>
              setExit(result, exit.key, exit.key === BACK ? '' : next),
            step
          )
      ),
  };
};

// Categories of a "classify reply" step. Keys are stable ("cat_1", "cat_2")
// and each category has its own exit.
export const addCategory = step => {
  const categories = step.categories || [];
  const keys = categories.map(category => category.key);
  let number = 1;
  while (keys.includes(`cat_${number}`)) number += 1;
  const key = `cat_${number}`;
  return {
    ...step,
    categories: [...categories, { key, label: '', keywords: [] }],
    branches: { ...step.branches, [key]: '' },
  };
};

export const removeCategory = (step, key) => {
  const { [key]: removed, ...branches } = step.branches || {};
  return {
    ...step,
    categories: (step.categories || []).filter(
      category => category.key !== key
    ),
    branches,
  };
};

// `{ step_id: [messages] }` from the API error list; problems of the whole
// flow come under "flow".
export const errorsByStep = (stepErrors = []) =>
  stepErrors.reduce((result, error) => {
    const key = error.step_id || 'flow';
    return { ...result, [key]: [...(result[key] || []), error.message] };
  }, {});
