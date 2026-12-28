import { computed, provide, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  BACK,
  addStep,
  addStepAt,
  arrangeFlow,
  boardExits,
  connectSteps,
  duplicateStep,
  ensurePositions,
  errorsByStep,
  findStep,
  looseIds,
  normalizeFlow,
  removeStep,
  repeatTargets,
  replaceStep,
  stepsInOrder,
  wouldLoop,
} from '../helpers/stepGraph';
import { START_NODE, roundPosition } from '../../flowBoard/layout';
import { FIXED_REPLY_BRANCHES } from '../helpers/constants';

const SUMMARY = 'CRM_FOLLOWUPS.SUMMARY';
const MESSAGE_PREVIEW = 80;

const truncate = (text, size) =>
  text.length > size ? `${text.slice(0, size - 1)}…` : text;

// State of the follow-up on the editor: steps, the selected one, problems and
// the lists the forms pick from. Shared with the board, the list and the forms
// (they read it with inject('followupBuilder')). Nothing is saved until "Save".
export function useFollowupBuilder() {
  const { t } = useI18n();

  const flow = ref(normalizeFlow());
  const selectedId = ref(null);
  const stepErrors = ref([]);
  const isReadOnly = ref(false);
  const lookups = {
    funnels: ref([]),
    agents: ref([]),
    teams: ref([]),
    labels: ref([]),
    // Why the account AI cannot run now (from the AI settings), null when it can.
    aiBlockedReason: ref(null),
  };

  // In the order they run, which is also their number on the screen.
  const steps = computed(() => stepsInOrder(flow.value));
  const loose = computed(() => looseIds(flow.value));
  const errors = computed(() => errorsByStep(stepErrors.value));
  const selectedStep = computed(() => findStep(flow.value, selectedId.value));

  const select = id => {
    selectedId.value = id;
  };

  // Steps saved before the board get their places here, before the screen keeps
  // a copy to compare: a layout alone is not a change to save.
  const load = saved => {
    flow.value = ensurePositions(normalizeFlow(saved));
    if (!selectedStep.value) select(null);
  };

  const apply = result => {
    flow.value = result.flow;
    if (result.id) select(result.id);
    return result.id;
  };

  const add = (type, afterId = null) =>
    apply(addStep(flow.value, type, afterId));
  const addAt = (type, from, position) =>
    apply(addStepAt(flow.value, type, from, position));
  const duplicate = id => apply(duplicateStep(flow.value, id));

  const remove = id => {
    flow.value = removeStep(flow.value, id);
    if (selectedId.value === id) select(null);
  };

  const replace = step => {
    flow.value = replaceStep(flow.value, step);
  };

  const update = (id, changes) => {
    const step = findStep(flow.value, id);
    if (step) replace({ ...step, ...changes });
  };

  const setPosition = (id, position) =>
    update(id, { position: roundPosition(position) });

  const arrange = () => {
    flow.value = arrangeFlow(flow.value);
  };

  // Draws a line (an empty target removes it). Returns why it was refused:
  // "LOOP" or "REPEAT_BACK"; '' when it was drawn.
  const connect = (fromId, key, target) => {
    if (target) {
      if (!findStep(flow.value, target)) return '';
      if (key === BACK) {
        if (!repeatTargets(flow.value, fromId).includes(target)) {
          return 'REPEAT_BACK';
        }
      } else if (
        fromId !== START_NODE &&
        wouldLoop(flow.value, fromId, target)
      ) {
        return 'LOOP';
      }
    }
    flow.value = connectSteps(flow.value, fromId, key, target);
    return '';
  };

  const setStart = id => connect(START_NODE, 'start', id);

  // Texts shown on the cards ------------------------------------------------

  // "3. Send message", as on the cards.
  const stepName = id => {
    const index = steps.value.findIndex(step => step.id === id);
    if (index < 0) return '';
    return `${index + 1}. ${t(`CRM_FOLLOWUPS.STEP_TYPES.${steps.value[index].type}`)}`;
  };

  const durationText = ({ amount, unit } = {}) =>
    unit
      ? t(`CRM_FOLLOWUPS.UNITS_COUNT.${unit}`, { count: amount }, amount)
      : '';

  const stageName = (funnelId, stageId) => {
    const funnel = lookups.funnels.value.find(
      item => String(item.id) === String(funnelId)
    );
    const stage = funnel?.stages?.find(
      item => String(item.id) === String(stageId)
    );
    return stage ? `${funnel.name} · ${stage.name}` : '';
  };

  const assigneeName = step => {
    if (step.user_id) {
      return (
        lookups.agents.value.find(
          agent => String(agent.id) === String(step.user_id)
        )?.name || ''
      );
    }
    if (step.team_id) {
      return (
        lookups.teams.value.find(
          team => String(team.id) === String(step.team_id)
        )?.name || ''
      );
    }
    return '';
  };

  const conditionText = step => {
    switch (step.rule) {
      case 'replied':
        return t(`${SUMMARY}.CONDITION_REPLIED`);
      case 'has_label':
        return step.label
          ? t(`${SUMMARY}.CONDITION_LABEL`, { label: step.label })
          : '';
      case 'in_stage': {
        const stage = stageName(step.funnel_id, step.stage_id);
        return stage ? t(`${SUMMARY}.CONDITION_STAGE`, { stage }) : '';
      }
      case 'conversation_status':
        return step.status
          ? t(`${SUMMARY}.CONDITION_STATUS`, {
              status: t(`CRM_FOLLOWUPS.CONVERSATION_STATUSES.${step.status}`),
            })
          : '';
      default:
        return '';
    }
  };

  const actionText = step => {
    switch (step.kind) {
      case 'move_stage': {
        const stage = stageName(step.funnel_id, step.stage_id);
        return stage ? t(`${SUMMARY}.ACTION_MOVE`, { stage }) : '';
      }
      case 'add_label':
        return step.label
          ? t(`${SUMMARY}.ACTION_LABEL`, { label: step.label })
          : '';
      case 'assign': {
        const name = assigneeName(step);
        return name ? t(`${SUMMARY}.ACTION_ASSIGN`, { name }) : '';
      }
      case 'handoff_alert':
        return step.title?.trim()
          ? t(`${SUMMARY}.ACTION_ALERT`, { title: step.title.trim() })
          : '';
      default:
        return '';
    }
  };

  const describe = step => {
    switch (step.type) {
      case 'wait': {
        const duration = durationText(step);
        return duration ? t(`${SUMMARY}.WAIT`, { duration }) : '';
      }
      case 'send_message': {
        const content = (step.content || '').trim();
        return content ? truncate(content, MESSAGE_PREVIEW) : '';
      }
      case 'condition':
        return conditionText(step);
      case 'classify_reply': {
        const duration = durationText(step.wait_up_to);
        return duration ? t(`${SUMMARY}.CLASSIFY`, { duration }) : '';
      }
      case 'action':
        return actionText(step);
      case 'repeat': {
        const target = stepName(step.target_step_id);
        return target
          ? t(
              `${SUMMARY}.REPEAT`,
              { step: target, count: step.max_times },
              Number(step.max_times) || 1
            )
          : '';
      }
      case 'end':
        return t(`${SUMMARY}.END`);
      default:
        return '';
    }
  };

  // Where an exit goes, as on the cards and the forms.
  const exitLabel = (step, key) => {
    if (key === BACK) return t('CRM_FOLLOWUPS.EXITS.BACK');
    if (key === 'next') {
      return step.type === 'repeat'
        ? t('CRM_FOLLOWUPS.EXITS.AFTER_REPEATS')
        : t('CRM_FOLLOWUPS.EXITS.NEXT');
    }
    if (step.type === 'condition' || FIXED_REPLY_BRANCHES.includes(key)) {
      return t(`CRM_FOLLOWUPS.BRANCHES.${key.toUpperCase()}`);
    }
    const category = (step.categories || []).find(item => item.key === key);
    return category?.label?.trim() || t('CRM_FOLLOWUPS.BRANCHES.UNNAMED');
  };

  const isTargetLost = step =>
    step.type === 'repeat' &&
    step.target_step_id &&
    !repeatTargets(flow.value, step.id).includes(step.target_step_id);

  // All a card shows about a step.
  const viewOf = step => ({
    title: stepName(step.id),
    summary: describe(step),
    isStart: flow.value.start === step.id,
    warnings: [
      !describe(step) && t('CRM_FOLLOWUPS.BUILDER.INCOMPLETE'),
      isTargetLost(step) && t('CRM_FOLLOWUPS.BUILDER.TARGET_LOST'),
      loose.value.has(step.id) && t('CRM_FOLLOWUPS.BUILDER.LOOSE'),
    ].filter(Boolean),
    problems: errors.value[step.id] || [],
    exits: boardExits(step).map(({ key, target }) => {
      const emptyLabel =
        key === BACK
          ? t('CRM_FOLLOWUPS.EXITS.CHOOSE')
          : t('CRM_FOLLOWUPS.EXITS.ENDS');
      return {
        key,
        target,
        label: exitLabel(step, key),
        emptyLabel,
        title: stepName(target) || emptyLabel,
      };
    }),
  });

  // Steps an exit can lead to without closing a loop.
  const exitOptions = id => [
    { value: '', label: t('CRM_FOLLOWUPS.EXITS.ENDS') },
    ...steps.value
      .filter(step => !wouldLoop(flow.value, id, step.id))
      .map(step => ({ value: step.id, label: stepName(step.id) })),
  ];

  const repeatOptions = id => {
    const targets = repeatTargets(flow.value, id);
    return steps.value
      .filter(step => targets.includes(step.id))
      .map(step => ({ value: step.id, label: stepName(step.id) }));
  };

  const builder = {
    flow,
    steps,
    selectedId,
    selectedStep,
    stepErrors,
    errors,
    isReadOnly,
    lookups,
    load,
    select,
    add,
    addAt,
    remove,
    duplicate,
    update,
    replace,
    setPosition,
    arrange,
    connect,
    setStart,
    stepName,
    exitLabel,
    viewOf,
    exitOptions,
    repeatOptions,
  };

  provide('followupBuilder', builder);
  return builder;
}
