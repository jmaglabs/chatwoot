import {
  addCategory,
  canMoveStep,
  childBranches,
  collectIds,
  countSteps,
  createStep,
  duplicateStep,
  errorsByStep,
  findStep,
  insertStep,
  locateStep,
  maxDepth,
  moveStep,
  newStepId,
  removeCategoryFromTree,
  removeStep,
  repeatTargets,
  replaceStep,
  sequenceDepth,
  updateStep,
  upgradeLegacySteps,
} from './stepTree';
import { LEGACY_ACTION_KINDS } from './constants';

const tree = () => [
  { id: 'wait_1', type: 'wait', amount: 1, unit: 'days' },
  { id: 'msg_1', type: 'send_message', content: 'Oi' },
  {
    id: 'cond_1',
    type: 'condition',
    rule: 'replied',
    yes: [{ id: 'end_1', type: 'end' }],
    no: [
      { id: 'msg_2', type: 'send_message', content: 'Ainda aí?' },
      { id: 'rep_1', type: 'repeat', target_step_id: 'wait_1', max_times: 2 },
    ],
  },
];

describe('follow-up step tree helpers', () => {
  it('lists the branches of conditions and reply classifications', () => {
    expect(childBranches(tree()[2]).map(branch => branch.key)).toEqual([
      'yes',
      'no',
    ]);
    const classify = {
      id: 'c',
      type: 'classify_reply',
      categories: [{ key: 'yes', label: 'Sim', keywords: ['sim'] }],
      branches: { yes: [{ id: 'x', type: 'end' }] },
    };
    expect(childBranches(classify).map(b => [b.key, b.steps.length])).toEqual([
      ['yes', 1],
      ['other', 0],
      ['no_reply', 0],
    ]);
    expect(childBranches({ id: 'w', type: 'wait' })).toEqual([]);
  });

  it('finds steps anywhere and tells where they are', () => {
    const steps = tree();
    expect(findStep(steps, 'msg_2').content).toBe('Ainda aí?');
    expect(locateStep(steps, 'rep_1')).toMatchObject({
      index: 1,
      parentId: 'cond_1',
      branch: 'no',
      depth: 2,
    });
    expect(findStep(steps, 'missing')).toBeNull();
    expect(countSteps(steps)).toBe(6);
    expect(maxDepth(steps)).toBe(2);
    expect(sequenceDepth(steps, null)).toBe(1);
    expect(sequenceDepth(steps, 'cond_1')).toBe(2);
  });

  it('creates steps with unused ids and blank choices', () => {
    const steps = tree();
    expect(newStepId(steps, 'msg')).toBe('msg_3');
    expect(newStepId(steps, 'send_message')).toBe('message_1');
    expect(createStep('wait', steps)).toEqual({
      id: 'wait_2',
      type: 'wait',
      amount: 1,
      unit: '',
    });
    expect(createStep('condition', steps)).toMatchObject({
      rule: '',
      yes: [],
      no: [],
    });
    expect(createStep('classify_reply', steps)).toMatchObject({
      mode: '',
      categories: [],
      branches: { other: [], no_reply: [] },
    });
    expect(createStep('action', steps).kind).toBe('');
  });

  it('inserts at the root and inside a branch without changing the input', () => {
    const steps = tree();
    const first = insertStep(steps, { index: 0 }, { id: 'n1', type: 'end' });
    expect(first[0].id).toBe('n1');
    expect(steps[0].id).toBe('wait_1');

    const inBranch = insertStep(
      steps,
      { parentId: 'cond_1', branch: 'yes', index: 0 },
      { id: 'n2', type: 'send_message', content: '' }
    );
    expect(findStep(inBranch, 'cond_1').yes.map(s => s.id)).toEqual([
      'n2',
      'end_1',
    ]);

    const appended = insertStep(
      steps,
      { parentId: 'cond_1', branch: 'no' },
      { id: 'n3', type: 'end' }
    );
    expect(findStep(appended, 'cond_1').no.at(-1).id).toBe('n3');
  });

  it('creates the branch list of a new category when inserting into it', () => {
    const steps = [
      {
        id: 'c',
        type: 'classify_reply',
        categories: [{ key: 'cat_1', label: 'Sim', keywords: ['sim'] }],
        branches: {},
      },
    ];
    const result = insertStep(
      steps,
      { parentId: 'c', branch: 'cat_1', index: 0 },
      { id: 'e', type: 'end' }
    );
    expect(result[0].branches.cat_1).toEqual([{ id: 'e', type: 'end' }]);
  });

  it('deletes a step with its branches and clears repeat targets', () => {
    const steps = tree();
    const withoutCondition = removeStep(steps, 'cond_1');
    expect(collectIds(withoutCondition)).toEqual(['wait_1', 'msg_1']);

    const withoutWait = removeStep(steps, 'wait_1');
    expect(findStep(withoutWait, 'rep_1').target_step_id).toBe('');
    expect(findStep(steps, 'rep_1').target_step_id).toBe('wait_1');
  });

  it('moves a step up or down inside its own list only', () => {
    const steps = tree();
    expect(moveStep(steps, 'msg_1', -1).map(s => s.id)).toEqual([
      'msg_1',
      'wait_1',
      'cond_1',
    ]);
    expect(findStep(moveStep(steps, 'msg_2', 1), 'cond_1').no[1].id).toBe(
      'msg_2'
    );
    expect(moveStep(steps, 'wait_1', -1)).toEqual(steps);
    expect(canMoveStep(steps, 'wait_1', -1)).toBe(false);
    expect(canMoveStep(steps, 'wait_1', 1)).toBe(true);
    expect(canMoveStep(steps, 'end_1', 1)).toBe(false);
  });

  it('duplicates a step with new ids and keeps inner repeats inside the copy', () => {
    const steps = [
      {
        id: 'condition_1',
        type: 'condition',
        rule: 'replied',
        yes: [],
        no: [
          { id: 'message_1', type: 'send_message', content: 'Oi' },
          {
            id: 'repeat_1',
            type: 'repeat',
            target_step_id: 'message_1',
            max_times: 2,
          },
        ],
      },
    ];
    const { steps: result, id } = duplicateStep(steps, 'condition_1');
    expect(id).toBe('condition_2');
    expect(result.map(s => s.id)).toEqual(['condition_1', 'condition_2']);
    const copy = result[1];
    expect(copy.no.map(s => s.id)).toEqual(['message_2', 'repeat_2']);
    expect(copy.no[1].target_step_id).toBe('message_2');
    expect(new Set(collectIds(result)).size).toBe(6);
  });

  it('updates the fields of one step', () => {
    const result = updateStep(tree(), 'msg_2', { content: 'Novo' });
    expect(findStep(result, 'msg_2').content).toBe('Novo');
  });

  it('replaces a step and drops the fields it no longer has', () => {
    const steps = [
      { id: 'a', type: 'action', kind: 'add_label', label: 'vip' },
      { id: 'e', type: 'end' },
    ];
    const result = replaceStep(steps, 'a', {
      id: 'a',
      type: 'action',
      kind: 'resolve',
    });
    expect(result[0]).toEqual({ id: 'a', type: 'action', kind: 'resolve' });
    expect(steps[0].label).toBe('vip');
  });

  it('offers earlier steps and enclosing steps as repeat targets', () => {
    expect(repeatTargets(tree(), 'rep_1')).toEqual([
      'msg_2',
      'wait_1',
      'msg_1',
      'cond_1',
    ]);
    expect(repeatTargets(tree(), 'wait_1')).toEqual([]);
  });

  it('adds and removes reply categories with their branches', () => {
    let step = createStep('classify_reply');
    step = addCategory(step, 'Sim');
    step = addCategory(step, 'Não');
    expect(step.categories.map(c => c.key)).toEqual(['cat_1', 'cat_2']);
    expect(Object.keys(step.branches)).toEqual([
      'other',
      'no_reply',
      'cat_1',
      'cat_2',
    ]);

    const steps = [
      { id: 'w', type: 'wait', amount: 1, unit: 'days' },
      {
        ...step,
        branches: {
          ...step.branches,
          cat_1: [{ id: 'r', type: 'repeat', target_step_id: 'w' }],
        },
      },
      { id: 'r2', type: 'repeat', target_step_id: 'r', max_times: 1 },
    ];
    const result = removeCategoryFromTree(steps, step.id, 'cat_1');
    const updated = findStep(result, step.id);
    expect(updated.categories.map(c => c.key)).toEqual(['cat_2']);
    expect(updated.branches.cat_1).toBeUndefined();
    expect(findStep(result, 'r2').target_step_id).toBe('');
  });

  it('groups API errors by step', () => {
    expect(
      errorsByStep([
        { step_id: 'msg_1', message: 'Escreva a mensagem.' },
        { step_id: null, message: 'Muitas etapas.' },
        { step_id: 'msg_1', message: 'Variável desconhecida.' },
      ])
    ).toEqual({
      msg_1: ['Escreva a mensagem.', 'Variável desconhecida.'],
      flow: ['Muitas etapas.'],
    });
  });

  it('turns old "open a case" steps, also inside branches, into alerts without changing the input', () => {
    const legacy = {
      id: 'act_1',
      type: 'action',
      kind: 'open_case',
      title: 'Ligar',
    };
    const steps = [
      {
        id: 'cond_1',
        type: 'condition',
        rule: 'replied',
        yes: [],
        no: [{ ...legacy, id: 'act_2' }],
      },
      legacy,
      { id: 'act_3', type: 'action', kind: 'resolve' },
    ];

    const upgraded = upgradeLegacySteps(steps, LEGACY_ACTION_KINDS);

    expect(findStep(upgraded, 'act_1')).toEqual({
      ...legacy,
      kind: 'handoff_alert',
    });
    expect(findStep(upgraded, 'act_2').kind).toBe('handoff_alert');
    expect(findStep(upgraded, 'act_3').kind).toBe('resolve');
    expect(legacy.kind).toBe('open_case');
  });
});
