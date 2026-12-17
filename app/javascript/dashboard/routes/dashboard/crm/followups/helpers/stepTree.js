import { FIXED_REPLY_BRANCHES } from './constants';

// Helpers for the step tree of a follow-up flow. A flow is a list of steps;
// "condition" steps hold two lists (yes/no) and "classify reply" steps hold one
// list per category plus "other" and "no_reply". Every helper returns a new
// tree and never changes the one it receives.

const clone = value => JSON.parse(JSON.stringify(value ?? []));

const isStep = step => step && typeof step === 'object' && !Array.isArray(step);

// Branches of a step in display order: [{ key, steps }].
export const childBranches = step => {
  if (!isStep(step)) return [];
  if (step.type === 'condition') {
    return ['yes', 'no'].map(key => ({
      key,
      steps: Array.isArray(step[key]) ? step[key] : [],
    }));
  }
  if (step.type === 'classify_reply') {
    const branches = step.branches || {};
    const keys = [
      ...(step.categories || []).map(category => category.key),
      ...FIXED_REPLY_BRANCHES,
    ];
    return keys.map(key => ({
      key,
      steps: Array.isArray(branches[key]) ? branches[key] : [],
    }));
  }
  return [];
};

// The list a branch of `step` points to, created when missing.
const branchList = (step, key) => {
  if (step.type === 'condition') {
    if (!Array.isArray(step[key])) step[key] = [];
    return step[key];
  }
  if (step.type === 'classify_reply') {
    step.branches = step.branches || {};
    if (!Array.isArray(step.branches[key])) step.branches[key] = [];
    return step.branches[key];
  }
  return null;
};

// Calls `visit(step, { sequence, index, parentId, branch, depth })` for every
// step, parents before children.
export const walkSteps = (steps, visit, parent = {}) => {
  const { parentId = null, branch = null, depth = 1 } = parent;
  (Array.isArray(steps) ? steps : []).forEach((step, index) => {
    if (!isStep(step)) return;
    visit(step, { sequence: steps, index, parentId, branch, depth });
    childBranches(step).forEach(child => {
      walkSteps(child.steps, visit, {
        parentId: step.id,
        branch: child.key,
        depth: depth + 1,
      });
    });
  });
};

// Copy of `steps` with renamed action kinds (LEGACY_ACTION_KINDS) updated.
export const upgradeLegacySteps = (steps, legacyKinds) => {
  const copy = JSON.parse(JSON.stringify(steps || []));
  walkSteps(copy, step => {
    if (step.type === 'action' && legacyKinds[step.kind]) {
      step.kind = legacyKinds[step.kind];
    }
  });
  return copy;
};

export const locateStep = (steps, id) => {
  let found = null;
  walkSteps(steps, (step, location) => {
    if (!found && step.id === id) found = { step, ...location };
  });
  return found;
};

export const findStep = (steps, id) => locateStep(steps, id)?.step || null;

export const countSteps = steps => {
  let count = 0;
  walkSteps(steps, () => {
    count += 1;
  });
  return count;
};

export const maxDepth = steps => {
  let depth = 0;
  walkSteps(steps, (_step, location) => {
    depth = Math.max(depth, location.depth);
  });
  return depth;
};

export const collectIds = steps => {
  const ids = [];
  walkSteps(steps, step => ids.push(step.id));
  return ids;
};

const ID_PREFIXES = {
  send_message: 'message',
  classify_reply: 'reply',
};

// A new id like "wait_3", unused in the tree (ids are 1-40 letters, digits,
// "_" or "-").
export const newStepId = (steps, type, taken = []) => {
  const used = new Set([...collectIds(steps), ...taken]);
  const prefix = (ID_PREFIXES[type] || String(type || 'step')).replace(
    /[^A-Za-z0-9_-]/g,
    ''
  );
  let number = 1;
  while (used.has(`${prefix}_${number}`)) number += 1;
  return `${prefix}_${number}`;
};

// A new step with empty choices: selects start blank on purpose, so the user
// always picks the rule, the unit or the action.
export const createStep = (type, steps = []) => {
  const id = newStepId(steps, type);
  switch (type) {
    case 'wait':
      return { id, type, amount: 1, unit: '' };
    case 'send_message':
      return { id, type, content: '' };
    case 'condition':
      return { id, type, rule: '', yes: [], no: [] };
    case 'classify_reply':
      return {
        id,
        type,
        mode: '',
        wait_up_to: { amount: 1, unit: '' },
        categories: [],
        branches: { other: [], no_reply: [] },
      };
    case 'action':
      return { id, type, kind: '' };
    case 'repeat':
      return { id, type, target_step_id: '', max_times: 1 };
    default:
      return { id, type: 'end' };
  }
};

// The list where steps go: the root (parentId null) or a branch of a step.
const targetSequence = (steps, parentId, branch) => {
  if (!parentId) return steps;
  const parent = findStep(steps, parentId);
  return parent ? branchList(parent, branch) : null;
};

// Inserts `step` at `index` of the root list or of a branch.
export const insertStep = (
  steps,
  { parentId = null, branch = null, index },
  step
) => {
  const tree = clone(steps);
  const sequence = targetSequence(tree, parentId, branch);
  if (!sequence) return tree;
  const position =
    index === undefined || index === null
      ? sequence.length
      : Math.max(0, Math.min(index, sequence.length));
  sequence.splice(position, 0, clone(step));
  return tree;
};

// Repeat steps that pointed to a removed step lose their target (the editor
// then asks for a new one).
const clearRepeatTargets = (tree, removedIds) => {
  walkSteps(tree, step => {
    if (step.type === 'repeat' && removedIds.includes(step.target_step_id)) {
      step.target_step_id = '';
    }
  });
};

export const removeStep = (steps, id) => {
  const tree = clone(steps);
  const location = locateStep(tree, id);
  if (!location) return tree;
  const removedIds = collectIds([location.step]);
  location.sequence.splice(location.index, 1);
  clearRepeatTargets(tree, removedIds);
  return tree;
};

// Moves a step one place up (-1) or down (+1) inside its own list.
export const moveStep = (steps, id, offset) => {
  const tree = clone(steps);
  const location = locateStep(tree, id);
  if (!location) return tree;
  const target = location.index + offset;
  if (target < 0 || target >= location.sequence.length) return tree;
  const [step] = location.sequence.splice(location.index, 1);
  location.sequence.splice(target, 0, step);
  return tree;
};

export const canMoveStep = (steps, id, offset) => {
  const location = locateStep(steps, id);
  if (!location) return false;
  const target = location.index + offset;
  return target >= 0 && target < location.sequence.length;
};

// Copies a step (and its branches) right after it, with new ids. Repeat steps
// inside the copy that pointed inside the copy follow the new ids.
export const duplicateStep = (steps, id) => {
  const tree = clone(steps);
  const location = locateStep(tree, id);
  if (!location) return { steps: tree, id: null };

  const copy = clone(location.step);
  const mapping = {};
  const taken = [];
  walkSteps([copy], step => {
    const fresh = newStepId(tree, step.type, taken);
    taken.push(fresh);
    mapping[step.id] = fresh;
    step.id = fresh;
  });
  walkSteps([copy], step => {
    if (step.type === 'repeat' && mapping[step.target_step_id]) {
      step.target_step_id = mapping[step.target_step_id];
    }
  });
  location.sequence.splice(location.index + 1, 0, copy);
  return { steps: tree, id: copy.id };
};

// Replaces the fields of one step (branches stay as they are unless given).
export const updateStep = (steps, id, changes) => {
  const tree = clone(steps);
  const step = findStep(tree, id);
  if (step) Object.assign(step, clone(changes));
  return tree;
};

// Puts a new version of a step in its place (fields not given are dropped,
// for example the stage of an action that became "resolve").
export const replaceStep = (steps, id, step) => {
  const tree = clone(steps);
  const location = locateStep(tree, id);
  if (location) location.sequence.splice(location.index, 1, clone(step));
  return tree;
};

// Steps a repeat may go back to (same rule as the backend): earlier steps of
// its own list and, for each step that holds it, that step and the ones
// before it.
export const repeatTargets = (steps, id) => {
  const location = locateStep(steps, id);
  if (!location) return [];
  const ids = location.sequence.slice(0, location.index).map(step => step.id);
  let parentId = location.parentId;
  while (parentId) {
    const parent = locateStep(steps, parentId);
    if (!parent) break;
    ids.push(
      ...parent.sequence.slice(0, parent.index + 1).map(step => step.id)
    );
    parentId = parent.parentId;
  }
  return [...new Set(ids)];
};

// Depth of a list: 1 at the root, 2 inside a branch of a root step...
export const sequenceDepth = (steps, parentId) =>
  parentId ? (locateStep(steps, parentId)?.depth || 0) + 1 : 1;

// Categories of a "classify reply" step. Keys are stable ("cat_1", "cat_2")
// and each category has its own branch.
export const addCategory = (step, label = '') => {
  const next = clone(step);
  const keys = (next.categories || []).map(category => category.key);
  let number = 1;
  while (keys.includes(`cat_${number}`)) number += 1;
  const key = `cat_${number}`;
  next.categories = [...(next.categories || []), { key, label, keywords: [] }];
  next.branches = { ...(next.branches || {}), [key]: [] };
  return next;
};

export const removeCategory = (step, key) => {
  const next = clone(step);
  next.categories = (next.categories || []).filter(
    category => category.key !== key
  );
  if (next.branches) delete next.branches[key];
  return next;
};

// Removes a category of a step in the tree; repeat steps that pointed into
// its branch lose their target.
export const removeCategoryFromTree = (steps, stepId, key) => {
  const step = findStep(steps, stepId);
  if (!step) return clone(steps);
  const removedIds = collectIds(step.branches?.[key] || []);
  const tree = updateStep(steps, stepId, removeCategory(step, key));
  clearRepeatTargets(tree, removedIds);
  return tree;
};

// `{ step_id: [messages] }` from the API error list; problems of the whole
// tree come under "flow".
export const errorsByStep = (stepErrors = []) =>
  stepErrors.reduce((result, error) => {
    const key = error.step_id || 'flow';
    result[key] = [...(result[key] || []), error.message];
    return result;
  }, {});
