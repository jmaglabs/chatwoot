import { START_NODE } from '../../flowBoard/layout';
import {
  addCategory,
  addStep,
  addStepAt,
  boardExits,
  connectSteps,
  createStep,
  duplicateStep,
  ensurePositions,
  errorsByStep,
  findStep,
  looseIds,
  normalizeFlow,
  removeCategory,
  removeStep,
  repeatTargets,
  setExit,
  stepExits,
  stepsInOrder,
  wouldLoop,
} from './stepGraph';

// wait → condition (yes: message, no: repeat → wait) → both to "last".
const flow = () =>
  ensurePositions({
    start: 'wait',
    blocks: [
      { id: 'last', type: 'action', kind: 'add_label', label: 'vip', next: '' },
      { id: 'wait', type: 'wait', amount: 1, unit: 'days', next: 'check' },
      { id: 'message', type: 'send_message', content: 'Oi', next: 'last' },
      {
        id: 'check',
        type: 'condition',
        rule: 'x',
        yes: 'message',
        no: 'again',
      },
      {
        id: 'again',
        type: 'repeat',
        target_step_id: 'wait',
        max_times: 2,
        next: 'last',
      },
    ],
  });

const ids = steps => steps.map(step => step.id);
const linear = () =>
  ensurePositions({
    start: 'a',
    blocks: [
      { id: 'a', type: 'wait', next: 'b' },
      { id: 'b', type: 'send_message', next: 'c' },
      { id: 'c', type: 'end' },
    ],
  });

describe('stepGraph', () => {
  describe('normalizeFlow', () => {
    it('gives an empty flow for a new follow-up', () => {
      expect(normalizeFlow(undefined)).toEqual({ start: '', blocks: [] });
      expect(normalizeFlow([])).toEqual({ start: '', blocks: [] });
    });

    it('updates renamed actions and does not share the saved object', () => {
      const saved = {
        start: 'a',
        blocks: [{ id: 'a', type: 'action', kind: 'open_case', next: null }],
      };
      const result = normalizeFlow(saved);
      expect(result.blocks[0].kind).toBe('handoff_alert');
      expect(saved.blocks[0].kind).toBe('open_case');
    });
  });

  describe('exits', () => {
    it('gives the exits of each kind of step, the empty ones too', () => {
      const keys = step => stepExits(step).map(exit => exit.key);
      expect(keys({ type: 'wait', next: null })).toEqual(['next']);
      expect(keys({ type: 'condition' })).toEqual(['yes', 'no']);
      expect(
        keys({ type: 'classify_reply', categories: [{ key: 'cat_1' }] })
      ).toEqual(['cat_1', 'other', 'no_reply']);
      expect(keys({ type: 'end' })).toEqual([]);
      expect(stepExits({ type: 'wait', next: null })[0].target).toBe('');
    });

    it('shows the way back of "repeat" only on the board', () => {
      const again = findStep(flow(), 'again');
      expect(stepExits(again)).toEqual([{ key: 'next', target: 'last' }]);
      expect(boardExits(again)).toEqual([
        { key: 'back', target: 'wait' },
        { key: 'next', target: 'last' },
      ]);
    });

    it('sets an exit and ignores one the step does not have', () => {
      const end = { id: 'e', type: 'end' };
      expect(setExit(end, 'next', 'a')).toBe(end);
      const reply = { type: 'classify_reply', branches: { other: 'a' } };
      expect(setExit(reply, 'no_reply', 'b').branches).toEqual({
        other: 'a',
        no_reply: 'b',
      });
      expect(
        setExit({ type: 'repeat', next: 'x' }, 'back', 'a').target_step_id
      ).toBe('a');
    });

    it('links the start and the steps', () => {
      expect(connectSteps(flow(), START_NODE, 'start', 'last').start).toBe(
        'last'
      );
      const result = connectSteps(flow(), 'check', 'no', 'last');
      expect(findStep(result, 'check').no).toBe('last');
    });
  });

  describe('loops', () => {
    it('refuses a line to the step itself or to one that leads to it', () => {
      expect(wouldLoop(flow(), 'wait', 'wait')).toBe(true);
      expect(wouldLoop(flow(), 'last', 'wait')).toBe(true);
      expect(wouldLoop(flow(), 'message', 'check')).toBe(true);
    });

    it('accepts lines that only go forward, joins included', () => {
      expect(wouldLoop(flow(), 'wait', 'last')).toBe(false);
      expect(wouldLoop(flow(), 'message', 'again')).toBe(false);
      expect(wouldLoop(flow(), 'wait', '')).toBe(false);
    });

    it('offers "repeat" only the steps that lead to it', () => {
      expect(repeatTargets(flow(), 'again').sort()).toEqual(['check', 'wait']);
    });

    it('offers any other step while the "repeat" is not linked', () => {
      const loose = connectSteps(flow(), 'check', 'no', '');
      expect(repeatTargets(loose, 'again')).toHaveLength(4);
    });
  });

  describe('order', () => {
    it('numbers the steps as they run, the join after both paths', () => {
      expect(ids(stepsInOrder(flow()))).toEqual([
        'wait',
        'check',
        'message',
        'again',
        'last',
      ]);
    });

    it('leaves the steps that never run to the end', () => {
      const cut = connectSteps(flow(), 'check', 'yes', '');
      expect(ids(stepsInOrder(cut)).pop()).toBe('message');
      expect([...looseIds(cut)]).toEqual(['message']);
    });
  });

  describe('adding', () => {
    it('makes the first step the start', () => {
      const result = addStep(normalizeFlow(), 'wait');
      expect(result.id).toBe('wait_1');
      expect(result.flow.start).toBe('wait_1');
      expect(result.flow.blocks[0].position).toEqual({ x: 0, y: 0 });
    });

    it('puts a step between two', () => {
      const { flow: result, id } = addStep(linear(), 'wait', 'a');
      expect(findStep(result, 'a').next).toBe(id);
      expect(findStep(result, id).next).toBe('b');
    });

    it('goes to the end of the path, before the "end" step', () => {
      const { flow: result, id } = addStep(linear(), 'send_message');
      expect(findStep(result, 'b').next).toBe(id);
      expect(findStep(result, id).next).toBe('c');
    });

    it('sends every path of a condition in the middle to the next step', () => {
      const { flow: result, id } = addStep(linear(), 'condition', 'a');
      expect(findStep(result, id)).toMatchObject({ yes: 'b', no: 'b' });
    });

    it('never cuts the path with an "end" step in the middle', () => {
      const { flow: result, id } = addStep(linear(), 'end', 'a');
      expect(findStep(result, 'a').next).toBe('b');
      expect(looseIds(result).has(id)).toBe(true);
    });

    it('leaves the step loose when the open one has many paths', () => {
      const { flow: result, id } = addStep(flow(), 'wait', 'check');
      expect(looseIds(result).has(id)).toBe(true);
      expect(findStep(result, 'check')).toMatchObject({
        yes: 'message',
        no: 'again',
      });
    });

    it('links a step dropped from a line to that exit', () => {
      const { flow: result, id } = addStepAt(
        flow(),
        'wait',
        { id: 'last', key: 'next' },
        { x: 10.4, y: 20.6 }
      );
      expect(findStep(result, 'last').next).toBe(id);
      expect(findStep(result, id).position).toEqual({ x: 10, y: 21 });
    });

    it('starts blank fields blank, so the person always picks', () => {
      expect(createStep(flow(), 'wait')).toMatchObject({ unit: '', next: '' });
      expect(createStep(flow(), 'repeat')).toMatchObject({
        target_step_id: '',
        max_times: 1,
      });
    });
  });

  it('copies a step with its exits, not linked to the start', () => {
    const { flow: result, id } = duplicateStep(flow(), 'message');
    expect(findStep(result, id)).toMatchObject({ content: 'Oi', next: 'last' });
    expect(looseIds(result).has(id)).toBe(true);
  });

  describe('removing', () => {
    it('joins the path around the step', () => {
      const result = removeStep(linear(), 'b');
      expect(findStep(result, 'a').next).toBe('c');
      expect(removeStep(linear(), 'a').start).toBe('b');
    });

    it('clears the lines to a step with many paths', () => {
      const result = removeStep(flow(), 'check');
      expect(findStep(result, 'wait').next).toBe('');
    });

    it('clears the way back to a removed step, not its next one', () => {
      const result = removeStep(flow(), 'wait');
      expect(findStep(result, 'again').target_step_id).toBe('');
      expect(result.start).toBe('check');
    });
  });

  it('gives each category its own exit and takes it away with it', () => {
    const step = addCategory({
      type: 'classify_reply',
      categories: [],
      branches: { other: 'a', no_reply: '' },
    });
    expect(step.branches).toEqual({ other: 'a', no_reply: '', cat_1: '' });
    expect(removeCategory(step, 'cat_1').branches).toEqual({
      other: 'a',
      no_reply: '',
    });
  });

  it('groups the errors by step, the general ones under "flow"', () => {
    expect(
      errorsByStep([
        { step_id: 'a', message: '1' },
        { step_id: 'a', message: '2' },
        { step_id: null, message: '3' },
      ])
    ).toEqual({ a: ['1', '2'], flow: ['3'] });
  });
});
