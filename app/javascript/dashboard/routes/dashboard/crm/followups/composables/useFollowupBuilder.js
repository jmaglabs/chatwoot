import { computed, provide, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  countSteps,
  createStep,
  duplicateStep,
  errorsByStep,
  findStep,
  insertStep,
  moveStep,
  removeCategoryFromTree,
  removeStep,
  replaceStep,
  updateStep,
  upgradeLegacySteps,
} from '../helpers/stepTree';
import { LEGACY_ACTION_KINDS } from '../helpers/constants';

const SUMMARY = 'CRM_FOLLOWUPS.SUMMARY';
const MESSAGE_PREVIEW = 80;

const truncate = (text, size) =>
  text.length > size ? `${text.slice(0, size - 1)}…` : text;

// State of the flow builder shared by the recursive step components (they
// read it with inject('followupBuilder')).
export function useFollowupBuilder() {
  const { t } = useI18n();

  const steps = ref([]);
  const selectedId = ref(null);
  const stepErrors = ref([]);
  const isReadOnly = ref(false);
  const isDirty = ref(false);
  const lookups = {
    funnels: ref([]),
    agents: ref([]),
    teams: ref([]),
    labels: ref([]),
    // Why the account AI cannot run now (from the AI settings), null when it can.
    aiBlockedReason: ref(null),
  };

  const stepCount = computed(() => countSteps(steps.value));
  const errors = computed(() => errorsByStep(stepErrors.value));
  const selectedStep = computed(() =>
    selectedId.value ? findStep(steps.value, selectedId.value) : null
  );

  const change = next => {
    steps.value = next;
    isDirty.value = true;
  };

  const load = (initialSteps = []) => {
    steps.value = upgradeLegacySteps(initialSteps, LEGACY_ACTION_KINDS);
    selectedId.value = null;
    stepErrors.value = [];
    isDirty.value = false;
  };

  const select = id => {
    selectedId.value = id;
  };

  const insert = (location, type) => {
    const step = createStep(type, steps.value);
    change(insertStep(steps.value, location, step));
    selectedId.value = step.id;
  };

  const remove = id => {
    change(removeStep(steps.value, id));
    if (selectedId.value && !findStep(steps.value, selectedId.value)) {
      selectedId.value = null;
    }
  };

  const duplicate = id => {
    const result = duplicateStep(steps.value, id);
    change(result.steps);
    if (result.id) selectedId.value = result.id;
  };

  const move = (id, offset) => change(moveStep(steps.value, id, offset));

  const update = (id, changes) => change(updateStep(steps.value, id, changes));

  const replace = (id, step) => change(replaceStep(steps.value, id, step));

  const removeCategory = (id, key) =>
    change(removeCategoryFromTree(steps.value, id, key));

  // Texts shown on the cards ------------------------------------------------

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
      case 'resolve':
        return t(`${SUMMARY}.ACTION_RESOLVE`);
      case 'handoff_alert':
        return step.title?.trim()
          ? t(`${SUMMARY}.ACTION_ALERT`, { title: step.title.trim() })
          : '';
      default:
        return '';
    }
  };

  const describe = (step, { nested = false } = {}) => {
    if (!step) return '';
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
        const target = nested
          ? null
          : findStep(steps.value, step.target_step_id);
        if (!target) return '';
        const type = t(`CRM_FOLLOWUPS.STEP_TYPES.${target.type}`);
        const text = describe(target, { nested: true });
        return t(
          `${SUMMARY}.REPEAT`,
          { step: text ? `${type}: ${text}` : type, count: step.max_times },
          Number(step.max_times) || 1
        );
      }
      case 'end':
        return t(`${SUMMARY}.END`);
      default:
        return '';
    }
  };

  // Short name of a step, used by "repeat" ("goes back to ...").
  const stepName = id => {
    const step = findStep(steps.value, id);
    if (!step) return '';
    const type = t(`CRM_FOLLOWUPS.STEP_TYPES.${step.type}`);
    const text = describe(step, { nested: true });
    return text ? `${type}: ${text}` : type;
  };

  const branchLabel = (step, key) => {
    if (step.type === 'condition') {
      return t(`CRM_FOLLOWUPS.BRANCHES.${key.toUpperCase()}`);
    }
    if (key === 'other' || key === 'no_reply') {
      return t(`CRM_FOLLOWUPS.BRANCHES.${key.toUpperCase()}`);
    }
    const category = (step.categories || []).find(item => item.key === key);
    return category?.label?.trim() || t('CRM_FOLLOWUPS.BRANCHES.UNNAMED');
  };

  const builder = {
    steps,
    selectedId,
    selectedStep,
    stepErrors,
    errors,
    stepCount,
    isReadOnly,
    isDirty,
    lookups,
    load,
    select,
    insert,
    remove,
    duplicate,
    move,
    update,
    replace,
    removeCategory,
    describe,
    stepName,
    branchLabel,
    durationText,
  };

  provide('followupBuilder', builder);
  return builder;
}
