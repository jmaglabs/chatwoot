<script setup>
import { computed, inject } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import FlowBoard from '../../../flowBoard/FlowBoard.vue';
import FlowStartBox from '../../../flowBoard/FlowStartBox.vue';
import FollowupStepNode from './FollowupStepNode.vue';
import { START_NODE, startPosition } from '../../../flowBoard/layout';
import { BACK } from '../../helpers/stepGraph';
import { LIMITS, STEP_ICONS, STEP_TYPES } from '../../helpers/constants';

// The follow-up as a board (see FlowBoard). Lines are drawn, moved and removed
// there; the form of a step opens on the page ("edit"). A line that closes a
// loop is refused, with the reason: a follow-up sends messages on its own.
const props = defineProps({
  // The step (or START_NODE) whose form is open.
  openId: { type: String, default: null },
  // What starts it, in plain words, and its problems.
  startLines: { type: Array, default: () => [] },
  startProblems: { type: Array, default: () => [] },
});
const emit = defineEmits(['edit']);
const { t } = useI18n();
const builder = inject('followupBuilder');

const start = computed(() => ({
  position: startPosition(builder.flow.value),
  ariaLabel: t('CRM_FOLLOWUPS.TRIGGER.TITLE'),
}));

const boxes = computed(() =>
  builder.steps.value.map(step => ({
    id: step.id,
    position: step.position,
    ariaLabel: builder.stepName(step.id),
    data: { step, isSelected: props.openId === step.id },
  }))
);

const links = computed(() => {
  const lines = builder.steps.value.flatMap(step =>
    builder.viewOf(step).exits.map(({ key, target, label }) => ({
      source: step.id,
      key,
      target,
      name: `${builder.stepName(step.id)}, ${label}`,
      dashed: key === BACK,
    }))
  );
  lines.unshift({
    source: START_NODE,
    key: 'start',
    target: builder.flow.value.start,
    name: t('CRM_FOLLOWUPS.EXITS.FIRST'),
  });
  return lines
    .filter(({ target }) => builder.stepName(target))
    .map(({ name, ...line }) => ({
      ...line,
      label: `${name} → ${builder.stepName(line.target)}`,
    }));
});

const kinds = computed(() =>
  STEP_TYPES.map(type => ({
    type,
    label: t(`CRM_FOLLOWUPS.STEP_TYPES.${type}`),
    icon: STEP_ICONS[type],
  }))
);

const connect = (from, key, target) => {
  const refusal = builder.connect(from, key, target);
  if (refusal) useAlert(t(`CRM_FOLLOWUPS.CANVAS.${refusal}`));
};

const add = (type, from, position) => {
  const id = from
    ? builder.addAt(type, from, { x: position.x, y: position.y - 20 })
    : builder.add(type, props.openId);
  emit('edit', id);
};
</script>

<template>
  <FlowBoard
    board-id="followup-flow"
    text-scope="CRM_FOLLOWUPS.CANVAS"
    :start="start"
    :blocks="boxes"
    :links="links"
    :kinds="kinds"
    :add-label="t('CRM_FOLLOWUPS.BUILDER.ADD_STEP')"
    :can-add="builder.steps.value.length < LIMITS.MAX_STEPS"
    :can-add-from="(id, key) => key !== BACK"
    :open-id="openId"
    :is-read-only="builder.isReadOnly.value"
    @edit="emit('edit', $event)"
    @connect="connect"
    @remove="builder.remove"
    @move="builder.setPosition"
    @add="add"
    @arrange="builder.arrange"
  >
    <template #start>
      <FlowStartBox
        :title="t('CRM_FOLLOWUPS.TRIGGER.TITLE')"
        :lines="startLines"
        :problems="startProblems"
        :start-label="t('CRM_FOLLOWUPS.EXITS.FIRST')"
        :has-start="Boolean(builder.stepName(builder.flow.value.start))"
        :is-selected="openId === START_NODE"
      />
    </template>
    <template #block="{ id, data }">
      <FollowupStepNode :id="id" :data="data" />
    </template>
  </FlowBoard>
</template>
